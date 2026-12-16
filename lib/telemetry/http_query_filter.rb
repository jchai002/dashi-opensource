# Removes HTTP query content before spans reach any exporter (signed asset URLs can contain credentials).
module Telemetry
  class HttpQueryFilter
    def on_start(span, _parent_context)
      attributes = span.attributes || {}
      span.set_attribute("url.query", "[REDACTED]") if attributes.key?("url.query")
      %w[url.full http.url http.target].each do |key|
        value = attributes[key]
        span.set_attribute(key, value.split("?", 2).first) if value.is_a?(String) && value.include?("?")
      end
    end

    def on_finish(_span); end

    def force_flush(timeout: nil)
      OpenTelemetry::SDK::Trace::Export::SUCCESS
    end

    def shutdown(timeout: nil)
      OpenTelemetry::SDK::Trace::Export::SUCCESS
    end
  end
end
