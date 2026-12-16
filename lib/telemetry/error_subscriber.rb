# Bridges Rails error reports to correlated stack traces without exporting error messages.
require "json"
require "opentelemetry-api"

module Telemetry
  class ErrorSubscriber
    def report(error, handled:, severity:, context:, source: nil)
      span = OpenTelemetry::Trace.current_span
      # Backtrace frames retain source lines, not exception messages or local variables.
      frames = Array(error.backtrace).first(60).map { |line| line.delete_prefix("#{Rails.root}/") }
      attributes = { "exception.type" => error.class.name, "exception.stacktrace" => frames.join("\n"),
        "dashi.error.handled" => handled, "dashi.error.source" => source.to_s }
      span.add_event("exception", attributes: attributes)
      span.set_attribute("error.type", error.class.name)
      span.status = OpenTelemetry::Trace::Status.error("Application error reported") if severity == :error
      entry = { event: "application.error", error_type: error.class.name, stacktrace: frames,
        handled: handled, source: source, revision: ENV["APP_REVISION"] }
      if span.context.valid?
        entry.merge!(trace_id: span.context.hex_trace_id, span_id: span.context.hex_span_id)
      end
      Rails.logger.public_send(severity, JSON.generate(entry))
      Evidence.write("exception", attributes)
    rescue StandardError => reporting_error
      Rails.logger.warn("Error reporting failed (#{reporting_error.class.name})")
    end
  end
end
