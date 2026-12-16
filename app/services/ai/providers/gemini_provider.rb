require "net/http"
require "json"

# Google Gemini adapter using the Interactions REST API. Dashi owns history:
# store:false requests replay native steps through the shared provider tool loop.
module AI
  module Providers
    class GeminiProvider < Provider
      DEFAULT_MODEL = AI::ModelConfig::GEMINI_DEFAULT_MODEL
      ENDPOINT = "https://generativelanguage.googleapis.com/v1beta/interactions"
      API_REVISION = "2026-05-20"

      attr_reader :model, :fallback_model

      class ApiError < StandardError
        attr_reader :status, :error_message

        def initialize(status:, message:)
          @status = status.to_i
          @error_message = message
          super("Gemini API error (#{status}): #{message}")
        end

        def capacity_error?
          status == 503
        end
      end

      def self.fallback_model_for(model)
        case model
        when AI::ModelConfig::GEMINI_DM_MODEL then AI::ModelConfig::GEMINI_DEFAULT_MODEL
        when AI::ModelConfig::GEMINI_DEFAULT_MODEL then AI::ModelConfig::GEMINI_DM_MODEL
        end
      end

      def initialize(model: DEFAULT_MODEL, fallback_model: :auto)
        @model = model
        fallback_model = self.class.fallback_model_for(model) if fallback_model == :auto
        @fallback_model = fallback_model if fallback_model.present? && fallback_model != model
      end

      def draft(prompt:, system:, max_tokens: nil, images: nil)
        with_capacity_fallback(:draft) do |model, config, fallback|
          create_interaction(model: model, config: config, system: system, operation: :draft, fallback: fallback,
            input: [ { type: "user_input", content: input_content(prompt, images) } ],
            generation_config: generation_config(config, max_tokens || config[:draft_tokens]))
        end
      end

      def json_draft(prompt:, system:, max_tokens: nil, schema: nil, images: nil)
        format = { type: "text", mime_type: "application/json" }
        format[:schema] = normalize_schema(schema) if schema.present?

        with_capacity_fallback(:json_draft) do |model, config, fallback|
          create_interaction(model: model, config: config, system: system, operation: :json_draft, fallback: fallback,
            input: [ { type: "user_input", content: input_content(prompt, images) } ],
            generation_config: generation_config(config, max_tokens || config[:draft_tokens]),
            response_format: format)
        end
      end

      def chat(messages:, system:, max_tokens: nil, tools: nil)
        # A capacity fallback may start a tool conversation on another model.
        # Its native thought signatures must stay with that model thereafter.
        tool_turn = messages.reverse.find { |message| message[:provider_model].present? }
        active_model = tool_turn ? tool_turn[:provider_model] : @model
        has_tool_history = messages.any? { |message| message[:provider_content].present? || message[:tool_calls].present? }

        with_capacity_fallback(:chat, model: active_model, allow_fallback: !has_tool_history) do |model, config, fallback|
          create_interaction(model: model, config: config, system: system, operation: :chat, fallback: fallback,
            input: messages.flat_map { |message| format_message(message) },
            generation_config: generation_config(config, max_tokens || config[:chat_tokens], tools: tools.present?),
            tools: tools&.map { |tool| format_tool_declaration(tool) })
        end
      end

      private

      def build_assistant_tool_message(response)
        super.merge(provider_content: response.provider_content, provider_model: response.model)
      end

      def generation_config(config, max_tokens, tools: false)
        result = { max_output_tokens: max_tokens }
        level = config[:thinking_level]
        result[:thinking_level] = tools && level == "minimal" ? "medium" : level if level
        result
      end

      def with_capacity_fallback(operation, model: @model, allow_fallback: true)
        yield(model, AI::ModelConfig.for(model), false)
      rescue ApiError => e
        raise unless e.capacity_error? && allow_fallback && @fallback_model.present?

        Rails.logger.warn "[Gemini] #{model} returned #{e.status} for #{operation}; retrying with #{@fallback_model}"
        yield(@fallback_model, AI::ModelConfig.for(@fallback_model), true)
      end

      def create_interaction(model:, config:, system:, input:, generation_config:, operation:, fallback:, tools: nil, response_format: nil)
        body = { model: model, store: false, system_instruction: system,
          input: input, generation_config: generation_config }
        body[:tools] = tools if tools.present?
        body[:response_format] = response_format if response_format
        headers = { "Content-Type" => "application/json", "x-goog-api-key" => api_key, "Api-Revision" => API_REVISION }
        Telemetry::Tracing.model_call(provider: "gcp.gemini", model: model, operation: operation, fallback: fallback, input: body) do
          start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          response = Net::HTTP.post(URI(ENDPOINT), body.to_json, headers)
          elapsed_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000).to_i

          parse_response(response, elapsed_ms, model: model, config: config)
        end
      end

      def api_key
        ENV.fetch("GEMINI_API_KEY") { Rails.application.credentials.dig(:gemini_api_key) }
      end

      # The public interface calls these "images", but existing callers also
      # send PDFs and audio. Interactions requires an explicit media type.
      def input_content(prompt, media)
        [ { type: "text", text: prompt } ] + Array(media).map do |item|
          mime_type = item.fetch(:mime_type)
          # Active Storage/Marcel's WAV alias is not an Interactions MIME enum.
          mime_type = "audio/wav" if mime_type == "audio/x-wav"
          type = case mime_type
          when /\Aimage\// then "image"
          when /\Aaudio\// then "audio"
          when /\Avideo\// then "video"
          when "application/pdf" then "document"
          else raise ArgumentError, "Unsupported Gemini input MIME type: #{mime_type}"
          end
          { type: type, mime_type: mime_type, data: item.fetch(:data) }
        end
      end

      def format_message(message)
        case message[:role]
        when "user"
          [ { type: "user_input", content: [ { type: "text", text: message[:content] } ] } ]
        when "assistant"
          # Preserve every native step, including opaque thoughts and their
          # order. Rebuilding only text/function calls breaks stateless replay.
          return message[:provider_content] if message[:provider_content].present?

          steps = []
          steps << { type: "model_output", content: [ { type: "text", text: message[:content] } ] } if message[:content].present?
          Array(message[:tool_calls]).each do |call|
            raise ArgumentError, "Gemini tool history requires call IDs" if call[:id].blank?

            steps << { type: "function_call", id: call[:id], name: call[:name], arguments: call[:arguments] }
          end
          steps
        when "tool"
          raise ArgumentError, "Gemini tool results require a call ID and name" if message[:tool_call_id].blank? || message[:name].blank?

          [ { type: "function_result", call_id: message[:tool_call_id], name: message[:name],
            result: [ { type: "text", text: message[:content].to_s } ] } ]
        else
          raise ArgumentError, "Unsupported Gemini message role: #{message[:role]}"
        end
      end

      def format_tool_declaration(tool)
        properties = {}
        required = []
        (tool[:parameters] || {}).each do |name, spec|
          properties[name.to_s] = normalize_schema(spec.except(:required))
          required << name.to_s if spec[:required]
        end
        { type: "function", name: tool[:name], description: tool[:description],
          parameters: { type: "object", properties: properties, required: required } }.compact
      end

      # Existing callers use generateContent's uppercase schema type names.
      # Convert type values only, preserving property names, enum values, etc.
      def normalize_schema(value)
        case value
        when Hash
          value.to_h do |key, child|
            normalized = if key.to_s == "type" && child.is_a?(String)
              child.downcase
            else
              normalize_schema(child)
            end
            [ key.to_s, normalized ]
          end
        when Array then value.map { |child| normalize_schema(child) }
        else value
        end
      end

      def parse_response(response, elapsed_ms, model:, config:)
        data = JSON.parse(response.body)
        unless response.code.to_i.between?(200, 299)
          raise ApiError.new(status: response.code, message: data.dig("error", "message") || response.body.to_s.truncate(200))
        end
        status = data["status"]
        steps = data["steps"]
        unless %w[completed requires_action incomplete].include?(status) && steps.is_a?(Array)
          raise ApiError.new(status: 502, message: "Unexpected interaction result: #{status || 'missing status/steps'}")
        end

        calls = steps.select { |step| step["type"] == "function_call" }
        if calls.any? && (status != "requires_action" || calls.any? { |call| call["id"].blank? || call["name"].blank? || !call["arguments"].is_a?(Hash) })
          raise ApiError.new(status: 502, message: "Invalid or incomplete Gemini function call")
        end
        if status == "requires_action" && calls.empty?
          raise ApiError.new(status: 502, message: "Gemini requires an unsupported action")
        end
        text = steps.select { |step| step["type"] == "model_output" }.flat_map { |step| Array(step["content"]) }
          .select { |content| content["type"] == "text" }.map { |content| content["text"] }.join
        usage = data["usage"] || {}
        input_tokens = usage["total_input_tokens"] || 0
        output_tokens = (usage["total_output_tokens"] || 0) + (usage["total_thought_tokens"] || 0)
        cost = (input_tokens * config[:input_cents_per_m] + output_tokens * config[:output_cents_per_m]) / 1_000_000.0

        AI::Response.new(text: text, model: data["model"].presence || model, latency_ms: elapsed_ms,
          input_tokens: input_tokens, output_tokens: output_tokens, cost_cents: cost.round(4),
          tool_calls: calls.map { |call| { id: call["id"], name: call["name"], arguments: call["arguments"] } }.presence,
          finish_reason: status == "incomplete" ? "MAX_TOKENS" : status,
          provider_content: steps.deep_dup)
      rescue JSON::ParserError
        raise ApiError.new(status: response.code.to_i.between?(200, 299) ? 502 : response.code,
          message: "Non-JSON Gemini response: #{response.body.to_s.truncate(200)}")
      end
    end
  end
end
