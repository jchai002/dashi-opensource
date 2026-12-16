# Shared application spans. The API is a no-op until the opt-in SDK is configured.
require "opentelemetry-api"

module Telemetry
  module Tracing
    def self.in_span(name, attributes: {}, **options, &block)
      OpenTelemetry.tracer_provider.tracer("dashi").in_span(name, attributes: attributes, **options, &block)
    end

    def self.ai_response(span, response)
      span.set_attribute("gen_ai.response.model", response.model)
      span.set_attribute("gen_ai.usage.input_tokens", response.input_tokens)
      span.set_attribute("gen_ai.usage.output_tokens", response.output_tokens)
      span.set_attribute("dashi.ai.estimated_cost_cents", response.cost_cents)
      span.set_attribute("gen_ai.response.finish_reasons", [response.finish_reason]) if response.finish_reason
    end

    # One span per actual provider attempt, not per public wrapper or tool loop.
    # Keep exception bodies out of these spans; provider errors can echo model content.
    def self.model_call(provider:, model:, operation:, fallback: false, input: nil)
      attributes = {
        "gen_ai.provider.name" => provider, "gen_ai.operation.name" => "chat",
        "gen_ai.request.model" => model, "dashi.ai.operation" => operation.to_s,
        "dashi.ai.fallback" => fallback
      }
      in_span("chat #{model}", kind: :client,
        attributes: attributes, record_exception: false) do |span|
        Evidence.write("model.request", { provider: provider, model: model, operation: operation, input: input })
        response = yield
        Evidence.write("model.response", { model: response.model, text: response.text, tool_calls: response.tool_calls })
        ai_response(span, response)
        span.set_attribute("dashi.outcome", "success")
        response
      rescue StandardError => error
        Rails.error.report(error, handled: false, severity: :error, source: "ai.model")
        span.set_attribute("error.type", error.class.name)
        span.set_attribute("dashi.outcome", "failed")
        span.set_attribute("http.response.status_code", error.status) if error.respond_to?(:status)
        raise
      end
    end

    # All provider tool loops share this boundary. Only field names and bounded
    # result codes are exported; customer names, contacts and raw results stay out.
    def self.tool_call(call, round:)
      arguments = call[:arguments].is_a?(Hash) ? call[:arguments] : {}
      attributes = {
        "gen_ai.operation.name" => "execute_tool", "gen_ai.tool.type" => "function",
        "gen_ai.tool.name" => call[:name].to_s, "dashi.ai.round" => round,
        "dashi.tool.argument_keys" => arguments.keys.map(&:to_s).sort
      }
      attributes["gen_ai.tool.call.id"] = call[:id] if call[:id]
      if call[:name] == "manage_booking"
        action = arguments["action"]
        attributes["dashi.booking.action"] = %w[book cancel reschedule update restore check query lookup].include?(action) ? action : "unknown"
        attributes["dashi.booking.contact_supplied"] = !arguments["contact"].to_s.strip.empty?
      end
      in_span("execute_tool #{call[:name]}", attributes: attributes, record_exception: false) do |span|
        Evidence.write("tool.request", call)
        result = yield
        Evidence.write("tool.response", { id: call[:id], name: call[:name], result: result })
        code = tool_result_code(result)
        span.set_attribute("dashi.tool.result.code", code)
        span.set_attribute("dashi.outcome", {
          "CONFLICT" => "conflict", "INVALID_CONTACT" => "rejected", "INVALID_ARGUMENTS" => "rejected",
          "NOT_FOUND" => "not_found", "ERROR" => "failed"
        }.fetch(code, "success"))
        span.status = OpenTelemetry::Trace::Status.error("Tool handler returned error") if code == "ERROR"
        result
      rescue StandardError => error
        Rails.error.report(error, handled: false, severity: :error, source: "ai.tool")
        span.set_attribute("error.type", error.class.name)
        span.set_attribute("dashi.outcome", "failed")
        raise
      end
    end

    def self.tool_result_code(result)
      return "OK" unless result.is_a?(String)
      prefix = result[/\A(CONFIRMED|CANCELLED|RESCHEDULED|CONFLICT|INVALID_CONTACT):/, 1]
      return prefix if prefix
      return "INVALID_ARGUMENTS" if result.start_with?("Missing required", "Unknown action:", "Unknown tool:")
      return "NOT_FOUND" if result.start_with?("No matching booking", "No upcoming booking")
      return "ERROR" if result.start_with?("Error:")

      "OK"
    end
    private_class_method :tool_result_code

    def self.degraded(reason, attributes: {})
      span = OpenTelemetry::Trace.current_span
      span.set_attribute("dashi.outcome", "degraded")
      span.add_event(reason, attributes: attributes)
    end
  end
end
