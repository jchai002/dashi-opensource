# Boots isolated Rails processes to verify tracing activation, propagation, and content filtering.
require "rails_helper"
require "open3"

RSpec.describe "OpenTelemetry plumbing" do
  def run_rails(code, enabled:, env: {})
    output, errors, status = Open3.capture3(
      { "RAILS_ENV" => "test", "OTEL_ENABLED" => enabled.to_s, "OTEL_TRACES_EXPORTER" => "none",
        "OTEL_TRACES_SAMPLER" => "always_on", "OTEL_SERVICE_NAME" => "dashi-test",
        "OTEL_SDK_DISABLED" => "false" }.merge(env),
      RbConfig.ruby, "-r", Rails.root.join("config/environment").to_s, "-e", code,
      chdir: Rails.root.to_s
    )
    expect(status.success?).to be(true), "#{output}\n#{errors}"
    JSON.parse(output.lines.find { |line| line.start_with?("OTEL_RESULT=") }.delete_prefix("OTEL_RESULT="))
  end

  it "does not initialize the SDK when tracing is disabled" do
    result = run_rails('puts "OTEL_RESULT=#{JSON.generate(sdk_loaded: !!defined?(OpenTelemetry::SDK))}"', enabled: false)
    expect(result).to eq("sdk_loaded" => false)
  end

  it "respects the standard SDK kill switch" do
    result = run_rails('puts "OTEL_RESULT=#{JSON.generate(sdk_loaded: !!defined?(OpenTelemetry::SDK))}"', enabled: true,
      env: { "OTEL_SDK_DISABLED" => "true" })
    expect(result).to eq("sdk_loaded" => false)
  end

  it "subscribes to Rails errors and retains backtraces without loading the tracing SDK" do
    result = run_rails(<<~'RUBY', enabled: false)
      require "stringio"
      output = StringIO.new
      Rails.logger = ActiveSupport::Logger.new(output)
      begin
        raise IOError, "private-exception-message"
      rescue IOError => error
        Rails.error.report(error, handled: true, severity: :error)
      end
      puts "OTEL_RESULT=#{JSON.generate(sdk_loaded: !!defined?(OpenTelemetry::SDK), report: JSON.parse(output.string))}"
    RUBY
    expect(result["sdk_loaded"]).to be(false)
    expect(result["report"]).to include("event" => "application.error", "error_type" => "IOError", "handled" => true)
    expect(result["report"]["stacktrace"].first).to match(/-e:\d+/)
    expect(result.to_json).not_to include("private-exception-message")
  end

  it "traces Rails, serialized jobs and HTTP in context without exporting query/header/body secrets" do
    result = run_rails(<<~'RUBY', enabled: true)
      require "socket"
      require "net/http"
      require "opentelemetry/sdk/trace/export/in_memory_span_exporter"
      exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
      provider = OpenTelemetry.tracer_provider
      provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(exporter))

      session = ActionDispatch::Integration::Session.new(Rails.application)
      session.get("/up?token=synthetic-inbound-secret")
      raise "Health request failed" unless session.response.status == 200

      # A local mock HTTP server exercises the actual Net::HTTP patch without cloud calls.
      server = TCPServer.new("127.0.0.1", 0)
      received_headers = []
      listener = Thread.new do
        socket = server.accept
        while (line = socket.gets) && line != "\r\n"
          received_headers << line
        end
        length = received_headers.grep(/^content-length:/i).first.to_s.split(":", 2).last.to_i
        socket.read(length) if length.positive?
        socket.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK")
        socket.close
      end
      class TelemetrySpecJob < ApplicationJob
        def perform(url)
          uri = URI(url)
          Net::HTTP.start(uri.host, uri.port) do |http|
            request = Net::HTTP::Post.new(uri)
            request["Authorization"] = "Bearer synthetic-header-secret"
            request.body = "synthetic-body-secret"
            http.request(request)
          end
        end
      end
      ActiveJob::Base.queue_adapter = :test
      parent_trace = nil
      payload = nil
      provider.tracer("dashi.spec").in_span("otel.enqueue") do |span|
        parent_trace = span.context.hex_trace_id
        TelemetrySpecJob.perform_later("http://127.0.0.1:#{server.addr[1]}/ping?token=synthetic-outbound-secret")
        payload = ActiveJob::Base.queue_adapter.enqueued_jobs.last
      end
      # Execute outside the parent span after the same JSON boundary used by queue persistence.
      serialized = JSON.parse(JSON.generate(payload))
      ActiveJob::Base.execute(serialized)
      listener.join
      server.close
      provider.force_flush

      spans = exporter.finished_spans.map do |span|
        { name: span.name, kind: span.kind, trace: span.trace_id.unpack1("H*"),
          parent: span.parent_span_id.unpack1("H*"), attributes: span.attributes,
          resource: span.resource.attribute_enumerator.to_h }
      end
      puts "OTEL_RESULT=#{JSON.generate(spans: spans, parent_trace: parent_trace, propagated: payload.key?("__otel_headers"), received_traceparent: received_headers.grep(/^traceparent:/i).first)}"
    RUBY

    spans = result.fetch("spans")
    expect(spans).to include(hash_including("kind" => "server"))
    job = spans.find { |span| span["name"].include?("TelemetrySpecJob") && span["kind"] == "consumer" }
    http = spans.find { |span| span["kind"] == "client" }
    expect(job).to be_present
    expect(http).to be_present
    expect(job["trace"]).to eq(result["parent_trace"])
    expect(http["trace"]).to eq(job["trace"])
    expect(result["propagated"]).to be(true)
    expect(result["received_traceparent"]).to include(result["parent_trace"])
    expect(http["attributes"]["url.query"]).to eq("[REDACTED]")
    expect(http["resource"]).to include("service.name" => "dashi-test", "deployment.environment.name" => "test")
    expect(spans.to_json).not_to include("synthetic-inbound-secret", "synthetic-outbound-secret", "synthetic-header-secret", "synthetic-body-secret")
  end
end
