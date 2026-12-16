# Verifies shared tool spans and a complete booking conversation using mocked model HTTP.
require "rails_helper"
require "opentelemetry/sdk"
require "opentelemetry/sdk/trace/export/in_memory_span_exporter"

RSpec.describe "Booking and shared tool tracing" do
  before do
    @exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    @tracer_provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    @tracer_provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(@exporter))
    allow(OpenTelemetry).to receive(:tracer_provider).and_return(@tracer_provider)
  end

  after { @tracer_provider.shutdown }

  let(:call) { { id: "booking-call", name: "manage_booking", arguments: { "action" => "book", "contact" => "sensitive-contact" } } }

  def spans(name)
    @exporter.finished_spans.select { |span| span.name == name }
  end

  it "returns the original tool result and records only metadata" do
    result = "CONFIRMED: sensitive-customer sensitive-contact"
    returned = Telemetry::Tracing.tool_call(call, round: 2) { result }
    expect(returned).to equal(result)
    span = spans("execute_tool manage_booking").first
    expect(span.attributes).to include(
      "gen_ai.tool.call.id" => "booking-call", "dashi.ai.round" => 2,
      "dashi.booking.action" => "book", "dashi.booking.contact_supplied" => true,
      "dashi.tool.argument_keys" => %w[action contact], "dashi.tool.result.code" => "CONFIRMED", "dashi.outcome" => "success"
    )
    expect([span.attributes, span.events].to_json).not_to include("sensitive-customer", "sensitive-contact")
  end

  { "CONFLICT: sensitive slot" => "conflict", "INVALID_CONTACT: sensitive contact" => "rejected",
    "Missing required field: customer" => "rejected", "No matching booking found for sensitive-name" => "not_found" }.each do |result, outcome|
    it "records #{outcome} as a handled business outcome" do
      expect(Telemetry::Tracing.tool_call(call, round: 1) { result }).to eq(result)
      span = spans("execute_tool manage_booking").first
      expect(span.attributes["dashi.outcome"]).to eq(outcome)
      expect(span.status.code).not_to eq(OpenTelemetry::Trace::Status::ERROR)
    end
  end

  it "marks caught handler errors as errors even when they are returned as strings" do
    result = "Error: sensitive internal details"
    expect(Telemetry::Tracing.tool_call(call, round: 1) { result }).to eq(result)
    span = spans("execute_tool manage_booking").first
    expect(span.status.code).to eq(OpenTelemetry::Trace::Status::ERROR)
    expect(span.attributes).to include("dashi.tool.result.code" => "ERROR", "dashi.outcome" => "failed")
    expect(span.attributes.to_json).not_to include("sensitive internal details")
  end

  it "rethrows the same exception without putting its message in the tool span" do
    error = RuntimeError.new("sensitive exception details")
    expect { Telemetry::Tracing.tool_call(call, round: 1) { raise error } }.to raise_error { |caught| expect(caught).to equal(error) }
    span = spans("execute_tool manage_booking").first
    expect(span.attributes).to include("error.type" => "RuntimeError", "dashi.outcome" => "failed")
    expect(span.events.map(&:name)).to eq(["exception"])
    expect(span.events.first.attributes).to include("exception.type" => "RuntimeError")
    expect(span.events.to_json).not_to include("sensitive exception details")
  end

  it "does not change how a handler receives missing arguments" do
    args = nil
    result = Telemetry::Tracing.tool_call(call.merge(arguments: args), round: 1) { args }
    expect(result).to be_nil
    expect(spans("execute_tool manage_booking").first.attributes["dashi.tool.argument_keys"]).to eq([])
  end

  it "marks round-budget exhaustion while preserving the existing return value and tool count" do
    provider = AI::Providers::MockProvider.new
    response = AI::Response.new(text: "", model: "mock-v1", latency_ms: 0, input_tokens: 0, output_tokens: 0, cost_cents: 0, tool_calls: [call])
    allow(provider).to receive(:chat).and_return(response)
    handler = spy("handler")
    allow(handler).to receive(:call).and_return("CONFIRMED: synthetic")
    expect(provider.chat_with_tools(messages: [], system: "", tools: [], tool_handler: handler)).to equal(response)
    expect(handler).to have_received(:call).exactly(AI::Provider::MAX_TOOL_ROUNDS).times
    expect(spans("execute_tool manage_booking").size).to eq(AI::Provider::MAX_TOOL_ROUNDS)
    expect(spans("ai.tool_loop").first.attributes["dashi.outcome"]).to eq("exhausted")
    expect(spans("ai.tool_loop").first.status.code).to eq(OpenTelemetry::Trace::Status::ERROR)
  end

  context "customer booking path" do
    let(:business) { create(:business, knowledge_base: "Business phone: 202-555-0123. Phone optional for bookings.") }
    let!(:resource) { create(:bookable_resource, :nail_tech, business: business) }
    let(:conversation) { create(:conversation, business: business) }
    let(:message) { create(:message, conversation: conversation, content: "I'm Maya. Book Tammy November 6, 2026 at 3pm.") }
    let(:endpoint) { AI::Providers::GeminiProvider::ENDPOINT }
    let(:args) { { "action" => "book", "customer" => "Maya", "date" => "2026-11-06", "start" => "15:00", "resource" => "Tammy" } }

    before do
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with("GEMINI_API_KEY").and_return("synthetic-api-key")
      allow(AI::ProviderFactory).to receive(:fast_provider).and_return(AI::Providers::GeminiProvider.new(model: AI::ModelConfig::GEMINI_FAST_MODEL))
      stub_request(:post, endpoint).with(body: hash_including("model" => AI::ModelConfig::GEMINI_FAST_MODEL))
        .to_return(body: interaction(text: args.to_json))
    end

    def interaction(text: nil, call: nil)
      { status: call ? "requires_action" : "completed",
        steps: call ? [{ type: "function_call", **call }] : [{ type: "model_output", content: [{ type: "text", text: text }] }],
        usage: { total_input_tokens: 10, total_output_tokens: 5 } }.to_json
    end

    def draft
      Brain.new(provider: AI::Providers::GeminiProvider.new(model: AI::ModelConfig::GEMINI_DM_MODEL)).handle_inbound(message)
    end

    it "connects intent, model rounds, rejected contact, corrected booking and reply in one trace" do
      stub_request(:post, endpoint).with(body: hash_including("model" => AI::ModelConfig::GEMINI_DM_MODEL))
        .to_return(body: interaction(call: { id: "bad-contact", name: "manage_booking", arguments: args.merge("contact" => "202-555-0123") }))
        .then.to_return(body: interaction(call: { id: "corrected-booking", name: "manage_booking", arguments: args }))
        .then.to_return(body: interaction(text: "sensitive-final-reply [CONFIDENCE: HIGH]"))
      draft

      root = spans("brain.handle_inbound").first
      intent = spans("booking.intent").first
      loop_span = spans("ai.tool_loop").first
      tools = spans("execute_tool manage_booking")
      validation = spans("booking.contact.validate")
      models = @exporter.finished_spans.select { |span| span.attributes["gen_ai.request.model"] }
      expect(@exporter.finished_spans.map(&:trace_id).uniq).to eq([root.trace_id])
      expect(intent.parent_span_id).to eq(root.span_id)
      expect(loop_span.parent_span_id).to eq(root.span_id)
      expect(tools.map(&:parent_span_id).uniq).to eq([loop_span.span_id])
      expect(validation.map(&:parent_span_id)).to eq([tools.first.span_id])
      expect(tools.map { |span| span.attributes["dashi.tool.result.code"] }).to eq(%w[INVALID_CONTACT CONFIRMED])
      expect(validation.map { |span| span.attributes["dashi.outcome"] }).to eq(["rejected"])
      expect(tools.map { |span| span.attributes["dashi.booking.contact_supplied"] }).to eq([true, false])
      expect(models.size).to eq(4)
      expect(root.attributes).to include("dashi.message.status" => "pending_approval", "dashi.booking.staged_actions" => 1, "dashi.reply.present" => true)
      expect(message.reload.booking_params.first["contact"]).to be_nil
      expect(@exporter.finished_spans.map { |span| [span.attributes, span.events] }.to_json).not_to include("Maya", "202-555-0123", "sensitive-final-reply", "synthetic-api-key")
    end

    it "records a real DB conflict as a handled outcome without changing the reply or staging actions" do
      zone = business.time_zone_object
      create(:booking, business: business, bookable_resource: resource, starts_at: zone.parse("2026-11-06 15:00"), ends_at: zone.parse("2026-11-06 16:00"))
      stub_request(:post, endpoint).with(body: hash_including("model" => AI::ModelConfig::GEMINI_DM_MODEL))
        .to_return(body: interaction(call: { id: "occupied-slot", name: "manage_booking", arguments: args }))
        .then.to_return(body: interaction(text: "That slot is occupied. [CONFIDENCE: HIGH]"))
      draft

      expect(spans("execute_tool manage_booking").first.attributes["dashi.outcome"]).to eq("conflict")
      expect(spans("execute_tool manage_booking").first.status.code).not_to eq(OpenTelemetry::Trace::Status::ERROR)
      expect(message.reload.booking_params).to be_nil
      expect(message.ai_draft).to eq("That slot is occupied.")
    end

    it "records acceptance of customer-supplied contact without exporting the value" do
      message.update!(content: "My phone is 415-555-0188")
      expect(BookingContactValidator.new(message).valid?("4155550188")).to be(true)
      expect(spans("booking.contact.validate").first.attributes).to include("dashi.outcome" => "accepted")
      expect(spans("booking.contact.validate").first.attributes.to_json).not_to include("4155550188", "415-555-0188")
    end

    it "exposes malformed intent output as degraded while preserving the parser's nil fallback" do
      stub_request(:post, endpoint).with(body: hash_including("model" => AI::ModelConfig::GEMINI_FAST_MODEL))
        .to_return(body: interaction(text: "not JSON"))
      expect(BookingIntentParser.new.parse(message.content, business: business)).to be_nil
      expect(spans("booking.intent").first.attributes["dashi.outcome"]).to eq("degraded")
      expect(spans("booking.intent").first.events.map(&:name)).to include("booking.intent.invalid_json")
    end
  end
end
