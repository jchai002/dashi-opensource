# Subscribe once, outside reloadable app code; works with tracing disabled as a local log sink.
require Rails.root.join("lib/telemetry/evidence")
require Rails.root.join("lib/telemetry/error_subscriber")
Rails.error.subscribe(Telemetry::ErrorSubscriber.new)
