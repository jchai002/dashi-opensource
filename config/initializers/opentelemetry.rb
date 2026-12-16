# Opt-in request, controller, job, and HTTP tracing; exporters use standard OTEL_* settings.
if ENV["OTEL_ENABLED"] == "true" && ENV["OTEL_SDK_DISABLED"] != "true"
  require "opentelemetry/sdk"
  require "opentelemetry/exporter/otlp"
  require "opentelemetry/instrumentation/rack"
  require "opentelemetry/instrumentation/action_pack"
  require "opentelemetry/instrumentation/active_job"
  require "opentelemetry/instrumentation/net/http"
  require Rails.root.join("lib/telemetry/http_query_filter")

  OpenTelemetry::SDK.configure do |config|
    config.service_name = ENV.fetch("OTEL_SERVICE_NAME", "dashi")
    attributes = { "deployment.environment.name" => Rails.env.to_s }
    attributes["service.version"] = ENV["APP_REVISION"] if ENV["APP_REVISION"].present?
    config.resource = OpenTelemetry::SDK::Resources::Resource.create(attributes)
    config.use "OpenTelemetry::Instrumentation::Rack"
    config.use "OpenTelemetry::Instrumentation::ActionPack"
    config.use "OpenTelemetry::Instrumentation::ActiveJob", propagation_style: :child, span_naming: :job_class
    config.use "OpenTelemetry::Instrumentation::Net::HTTP"
  end
  # Add after configuration so this filter does not replace the SDK's exporter processor.
  OpenTelemetry.tracer_provider.add_span_processor(Telemetry::HttpQueryFilter.new)
  at_exit { OpenTelemetry.tracer_provider.shutdown }
end
