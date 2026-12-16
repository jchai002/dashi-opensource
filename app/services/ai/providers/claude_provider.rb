# Anthropic Claude adapter. Uses the anthropic gem to call the Messages API.
# Pricing and token budgets are looked up from the shared AI::ModelConfig registry.
module AI
  module Providers
    class ClaudeProvider < Provider
      MODEL = "claude-sonnet-4-5-20250514"

      def initialize(client: nil)
        @client = client || Anthropic::Client.new(access_token: api_key)
        @config = AI::ModelConfig.for(MODEL)
      end

      def draft(prompt:, system:, max_tokens: nil, images: nil)
        create_message(messages: [ { role: "user", content: prompt } ], system: system,
          max_tokens: max_tokens || @config[:draft_tokens], operation: :draft)
      end

      # Multi-turn conversation — Claude Messages API natively supports
      # a messages array with alternating user/assistant roles.
      # tools: accepted but not yet implemented — stubbed for interface compatibility.
      def chat(messages:, system:, max_tokens: nil, tools: nil)
        if tools.present?
          Rails.logger.warn "[ClaudeProvider] Tool calling not yet implemented — tools ignored"
        end
        formatted = messages.map { |m| { role: m[:role], content: m[:content] } }
        create_message(messages: formatted, system: system,
          max_tokens: max_tokens || @config[:chat_tokens], operation: :chat)
      end

      private

      def create_message(messages:, system:, max_tokens:, operation:)
        Telemetry::Tracing.model_call(provider: "anthropic", model: MODEL, operation: operation,
          input: { messages: messages, system: system, max_tokens: max_tokens }) do
          start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
          response = @client.messages(parameters: {
            model: MODEL, system: system, messages: messages, max_tokens: max_tokens
          })
          elapsed_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start) * 1000).to_i
          usage = response["usage"] || {}

          AI::Response.new(
            text: response.dig("content", 0, "text"), model: MODEL, latency_ms: elapsed_ms,
            input_tokens: usage["input_tokens"] || 0, output_tokens: usage["output_tokens"] || 0,
            cost_cents: compute_cost(usage)
          )
        end
      rescue Faraday::Error, Anthropic::Error => e
        raise "Claude API error: #{e.message}"
      end

      def api_key
        ENV.fetch("ANTHROPIC_API_KEY") { Rails.application.credentials.dig(:anthropic_api_key) }
      end

      def compute_cost(usage)
        input_cost = (usage["input_tokens"] / 1_000_000.0) * @config[:input_cents_per_m]
        output_cost = (usage["output_tokens"] / 1_000_000.0) * @config[:output_cents_per_m]
        (input_cost + output_cost).round(4)
      end
    end
  end
end
