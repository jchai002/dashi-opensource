# Verifies local evidence, centralized error reports, filtering, retention and failure isolation.
require "rails_helper"
require "tmpdir"
require "opentelemetry/sdk"
require "opentelemetry/sdk/trace/export/in_memory_span_exporter"

RSpec.describe Telemetry::Evidence do
  before do
    @directory = Dir.mktmpdir
    @exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    @provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    @provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(@exporter))
    allow(OpenTelemetry).to receive(:tracer_provider).and_return(@provider)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("OTEL_ENABLED").and_return("true")
    allow(ENV).to receive(:[]).with("OTEL_SDK_DISABLED").and_return("false")
    allow(ENV).to receive(:[]).with("AI_EVIDENCE_ENABLED").and_return("true")
    allow(described_class).to receive(:directory).and_return(Pathname.new(@directory))
  end

  after do
    @provider.shutdown
    FileUtils.remove_entry(@directory)
  end

  def records
    Dir.glob(File.join(@directory, "*.jsonl")).flat_map { |path| File.readlines(path).map { |line| JSON.parse(line) } }
  end

  it "writes correlated Gemini input/output while keeping content out of exported spans" do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("GEMINI_API_KEY").and_return("credential-not-for-evidence")
    stub_request(:post, AI::Providers::GeminiProvider::ENDPOINT).with do |request|
      JSON.parse(request.body).dig("input", 0, "content", 0, "text") == "Book Tammy, phone 415-555-0188"
    end.to_return(body: {
      status: "completed", steps: [{ type: "model_output", content: [{ type: "text", text: "Available at 3pm" }] }]
    }.to_json)
    response = AI::Providers::GeminiProvider.new.draft(prompt: "Book Tammy, phone 415-555-0188", system: "Booking policy")
    expect(response.text).to eq("Available at 3pm")
    expect(records.map { |row| row["event"] }).to eq(%w[model.request model.response])
    span = @exporter.finished_spans.first
    expect(records.map { |row| row["trace_id"] }.uniq).to eq([span.hex_trace_id])
    expect(records.map { |row| row["span_id"] }.uniq).to eq([span.hex_span_id])
    expect(records.first.dig("payload", "input", "system_instruction")).to eq("Booking policy")
    expect(records.to_json).to include("Book Tammy", "[NUMBER]", "Available at 3pm")
    expect(records.to_json).not_to include("415-555-0188", "credential-not-for-evidence")
    expect([span.attributes, span.events].to_json).not_to include("Book Tammy", "Available at 3pm")
    path = Dir.glob(File.join(@directory, "*.jsonl")).first
    expect(File.stat(path).mode & 0o777).to eq(0o600)
  end

  it "captures Claude through its shared request boundary" do
    client = instance_double(Anthropic::Client)
    allow(client).to receive(:messages).and_return("content" => [{ "text" => "Claude reply" }], "usage" => { "input_tokens" => 1, "output_tokens" => 1 })
    AI::Providers::ClaudeProvider.new(client: client).draft(prompt: "Question", system: "Policy")
    expect(records.first.dig("payload", "input", "messages", 0, "content")).to eq("Question")
    expect(records.last.dig("payload", "text")).to eq("Claude reply")
  end

  it "filters nested secrets, binary media, URLs, signatures and thoughts without mutating history" do
    input = { "api_key" => "private-key", "messages" => [{ "type" => "thought", "text" => "private-thought" },
      { "type" => "text", "text" => "Contact a@b.com or 415-555-0188 https://host/path?token=private-url" },
      { "type" => "image", "data" => "private-image", "thought_signature" => "private-signature" }],
      "nested" => { "authorization" => "private-auth", "password" => "private-password" } }
    original = input.deep_dup
    Telemetry::Tracing.in_span("filter") { described_class.write("test", input) }
    expect(input).to eq(original)
    expect(records.to_json).not_to include("private-", "415-555-0188", "a@b.com")
  end

  it "filters JSON-encoded credentials while retaining dates useful for booking debugging" do
    filtered = described_class.filter('{"api_key":"encoded-private-value","date":"2026-11-06","contact":"415-555-0188"}')
    expect(filtered).not_to include("encoded-private-value", "415-555-0188")
    expect(JSON.parse(filtered)["date"]).to eq("2026-11-06")
  end

  it "reports rescued owner-tool exceptions through the same subscriber" do
    service = OperationsAgentService.new(provider: AI::Providers::MockProvider.new)
    allow(service).to receive(:handle_manage_booking).and_raise(IOError, "owner-private-message")
    result = Telemetry::Tracing.in_span("owner-tool") do
      service.send(:handle_tool_call, create(:business), "manage_booking", {})
    end
    expect(result).to eq("Error: owner-private-message")
    event = @exporter.finished_spans.first.events.first
    expect(event.attributes).to include("exception.type" => "IOError", "dashi.error.source" => "owner.tool")
    expect(event.attributes).not_to have_key("exception.message")
  end

  it "does not write when evidence is disabled or the SDK is disabled" do
    allow(ENV).to receive(:[]).with("AI_EVIDENCE_ENABLED").and_return("false")
    Telemetry::Tracing.in_span("disabled") { described_class.write("test", { text: "private" }) }
    allow(ENV).to receive(:[]).with("AI_EVIDENCE_ENABLED").and_return("true")
    allow(ENV).to receive(:[]).with("OTEL_SDK_DISABLED").and_return("true")
    Telemetry::Tracing.in_span("kill-switch") { described_class.write("test", {}) }
    expect(records).to be_empty
  end

  it "does not create uncorrelated evidence without an active span" do
    described_class.write("test", {})
    expect(records).to be_empty
  end

  it "deletes expired runs and evicts oldest runs to respect the disk cap" do
    old = Pathname.new(@directory).join("old.jsonl")
    old.write("old")
    File.utime(8.days.ago.to_time, 8.days.ago.to_time, old)
    large = Pathname.new(@directory).join("large.jsonl")
    large.write("x" * 131_072)
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("AI_EVIDENCE_MAX_BYTES", "104857600").and_return("131072")
    Telemetry::Tracing.in_span("retention") { described_class.write("test", {}) }
    expect(old).not_to exist
    expect(large).not_to exist
    expect(records.size).to eq(1)
    expect(Dir.glob(File.join(@directory, "*.jsonl")).sum { |path| File.size(path) }).to be <= 131_072
  end

  it "retains valid JSON with a truncation marker for oversized events" do
    Telemetry::Tracing.in_span("large") { described_class.write("test", Array.new(20) { "x" * 16000 }) }
    expect(records.first.dig("payload", "truncated")).to be(true)
  end

  it "does not break application behavior when storage fails" do
    allow(FileUtils).to receive(:mkdir_p).and_raise(Errno::EACCES)
    expect(Rails.logger).to receive(:warn).with("AI evidence write failed (Errno::EACCES)")
    expect { Telemetry::Tracing.in_span("storage") { described_class.write("test", {}) } }.not_to raise_error
  end

  it "reports rescued booking exceptions with a source line, one event and correlated logs" do
    business = create(:business)
    error = begin
      raise IOError, "private-message-that-must-not-be-exported"
    rescue IOError => caught
      caught
    end
    brain = Brain.new(provider: AI::Providers::MockProvider.new)
    allow(brain).to receive(:booking_tool_book).and_raise(error)
    allow(Rails.logger).to receive(:error)
    call = { id: "failure", name: "manage_booking", arguments: { "action" => "book" } }
    returned = Telemetry::Tracing.tool_call(call, round: 1) { brain.send(:handle_booking_tool, business, call[:name], call[:arguments]) }
    expect(returned).to eq("Error: private-message-that-must-not-be-exported")
    span = @exporter.finished_spans.first
    expect(span.status.code).to eq(OpenTelemetry::Trace::Status::ERROR)
    expect(span.events.size).to eq(1)
    expect(span.events.first.attributes).to include("exception.type" => "IOError", "dashi.error.handled" => true)
    expect(span.events.first.attributes["exception.stacktrace"]).to match(/spec\/lib\/telemetry\/evidence_spec.rb:\d+/)
    expect(span.events.to_json).not_to include("private-message-that-must-not-be-exported")
    expect(records.map { |row| row["event"] }).to eq(%w[tool.request exception tool.response])
    expect(Rails.logger).to have_received(:error).with(a_string_including(span.hex_trace_id, '"error_type":"IOError"', "evidence_spec.rb:"))
  end

  it "logs reports even when there is no SDK or active span" do
    allow(OpenTelemetry).to receive(:tracer_provider).and_return(OpenTelemetry::Trace::TracerProvider.new)
    expect(Rails.logger).to receive(:error).with(a_string_including('"error_type":"RuntimeError"'))
    Rails.error.report(RuntimeError.new("private"), severity: :error)
    expect(records).to be_empty
  end
end
