# Verifies one metadata-only span per real provider attempt without changing API behavior.
require "rails_helper"
require "opentelemetry/sdk"
require "opentelemetry/sdk/trace/export/in_memory_span_exporter"

RSpec.describe "Shared model-call tracing" do
  let(:endpoint) { AI::Providers::GeminiProvider::ENDPOINT }
  let(:model) { AI::ModelConfig::GEMINI_DEFAULT_MODEL }
  let(:provider) { AI::Providers::GeminiProvider.new }

  before do
    @exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    @tracer_provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    @tracer_provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(@exporter))
    allow(OpenTelemetry).to receive(:tracer_provider).and_return(@tracer_provider)
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("GEMINI_API_KEY").and_return("trace-secret-key")
  end

  after { @tracer_provider.shutdown }

  def interaction(text: "trace-secret-output", steps: nil, status: "completed", model: nil)
    { status: status, model: model,
      steps: steps || [{ type: "model_output", content: [{ type: "text", text: text }] }],
      usage: { total_input_tokens: 10, total_output_tokens: 5, total_thought_tokens: 2 } }.to_json
  end

  def model_spans
    @exporter.finished_spans.select { |span| span.attributes.key?("gen_ai.request.model") }
  end

  it "nests a successful Gemini attempt under its workflow, records actual model and usage, and excludes content" do
    stub_request(:post, endpoint).to_return(body: interaction(model: "reported-model-version"))
    result = Telemetry::Tracing.in_span("test.workflow") do
      provider.draft(prompt: "trace-secret-prompt", system: "trace-secret-system")
    end

    span = model_spans.fetch(0)
    root = @exporter.finished_spans.find { |item| item.name == "test.workflow" }
    expect(model_spans.size).to eq(1)
    expect(span.parent_span_id).to eq(root.span_id)
    expect(span.kind).to eq(:client)
    expect(span.attributes).to include(
      "gen_ai.provider.name" => "gcp.gemini", "gen_ai.request.model" => model,
      "gen_ai.response.model" => "reported-model-version", "dashi.ai.operation" => "draft",
      "gen_ai.usage.input_tokens" => 10, "gen_ai.usage.output_tokens" => 7,
      "dashi.ai.estimated_cost_cents" => result.cost_cents, "dashi.outcome" => "success"
    )
    expect(result.text).to eq("trace-secret-output")
    expect(model_spans.map { |item| [item.attributes, item.events] }.to_json).not_to include("trace-secret")
    expect(span.end_timestamp).to be >= span.start_timestamp
  end

  it "records json_draft once rather than adding a second public-wrapper span" do
    stub_request(:post, endpoint).to_return(body: interaction(text: '{"ok":true}'))
    expect(provider.json_draft(prompt: "JSON", system: "JSON").text).to eq('{"ok":true}')
    expect(model_spans.map { |span| span.attributes["dashi.ai.operation"] }).to eq(["json_draft"])
  end

  it "retains the failed primary attempt and records successful capacity fallback separately" do
    stub_request(:post, endpoint).with(body: hash_including("model" => model))
      .to_return(status: 503, body: '{"error":{"message":"Busy"}}')
    fallback = AI::ModelConfig::GEMINI_DM_MODEL
    stub_request(:post, endpoint).with(body: hash_including("model" => fallback)).to_return(body: interaction)

    expect(provider.draft(prompt: "Hello", system: "Reply").model).to eq(fallback)
    failed, succeeded = model_spans
    expect(model_spans.size).to eq(2)
    expect(failed.status.code).to eq(OpenTelemetry::Trace::Status::ERROR)
    expect(failed.attributes).to include("gen_ai.request.model" => model, "http.response.status_code" => 503, "dashi.ai.fallback" => false)
    expect(failed.attributes).not_to have_key("gen_ai.usage.input_tokens")
    expect(succeeded.attributes).to include("gen_ai.request.model" => fallback, "dashi.ai.fallback" => true, "dashi.outcome" => "success")
    expect(model_spans.sum { |span| span.attributes.fetch("gen_ai.usage.input_tokens", 0) }).to eq(10)
  end

  it "records each actual tool-loop model round once" do
    call = { type: "function_call", id: "lookup-1", name: "lookup", arguments: { date: "2026-11-05" } }
    stub_request(:post, endpoint)
      .to_return(body: interaction(steps: [call], status: "requires_action"))
      .then.to_return(body: interaction(text: "Available"))
    response = provider.chat_with_tools(messages: [{ role: "user", content: "Check tomorrow" }], system: "Check",
      tools: [{ name: "lookup", description: "Read schedule", parameters: { date: { type: "string", required: true } } }],
      tool_handler: ->(_name, _args) { "Available" })

    expect(response.text).to eq("Available")
    expect(model_spans.size).to eq(2)
    expect(model_spans.map { |span| span.attributes["dashi.ai.operation"] }).to eq(%w[chat chat])
    expect(model_spans.sum { |span| span.attributes["gen_ai.usage.input_tokens"] }).to eq(20)
  end

  it "preserves terminal API errors and excludes error bodies from model spans" do
    stub_request(:post, endpoint).to_return(status: 401, body: '{"error":{"message":"trace-secret-error-body"}}')
    expect { provider.draft(prompt: "Hello", system: "Reply") }
      .to raise_error(AI::Providers::GeminiProvider::ApiError, /trace-secret-error-body/)
    expect(model_spans.size).to eq(1)
    expect(model_spans.first.attributes).to include("dashi.outcome" => "failed", "http.response.status_code" => 401)
    expect(model_spans.first.events.map(&:name)).to eq(["exception"])
    expect(model_spans.first.events.first.attributes["exception.stacktrace"]).to be_present
    expect(model_spans.first.events.to_json).not_to include("trace-secret-error-body")
  end

  it "preserves transport errors and records their type without inventing usage" do
    stub_request(:post, endpoint).to_raise(Net::ReadTimeout)
    expect { provider.draft(prompt: "Hello", system: "Reply") }.to raise_error(Net::ReadTimeout)
    expect(model_spans.first.attributes).to include("error.type" => "Net::ReadTimeout", "dashi.outcome" => "failed")
    expect(model_spans.first.attributes).not_to have_key("dashi.ai.estimated_cost_cents")
  end

  it "returns the same response with a no-op tracer provider" do
    allow(OpenTelemetry).to receive(:tracer_provider).and_return(OpenTelemetry::Trace::TracerProvider.new)
    stub_request(:post, endpoint).to_return(body: interaction)
    expect(provider.draft(prompt: "Hello", system: "Reply").text).to eq("trace-secret-output")
    expect(@exporter.finished_spans).to be_empty
  end

  context "Claude" do
    let(:client) { instance_double(Anthropic::Client) }
    let(:claude) { AI::Providers::ClaudeProvider.new(client: client) }

    before do
      allow(client).to receive(:messages).and_return(
        "content" => [{ "text" => "Claude answer" }], "usage" => { "input_tokens" => 100, "output_tokens" => 50 }
      )
    end

    it "shares the same convention for drafts and preserves request/response fields" do
      response = claude.draft(prompt: "Hello", system: "Reply")
      expect(client).to have_received(:messages).with(parameters: {
        model: AI::Providers::ClaudeProvider::MODEL, system: "Reply",
        messages: [{ role: "user", content: "Hello" }], max_tokens: 1000
      })
      expect(response.text).to eq("Claude answer")
      expect(response.cost_cents).to eq(0.105)
      expect(model_spans.size).to eq(1)
      expect(model_spans.first.attributes).to include("gen_ai.provider.name" => "anthropic", "gen_ai.usage.input_tokens" => 100)
    end

    it "traces chat and inherited JSON drafting once each with their existing token limits" do
      claude.chat(messages: [{ role: "user", content: "Hi" }], system: "Reply")
      claude.json_draft(prompt: "JSON", system: "Reply")
      expect(model_spans.map { |span| span.attributes["dashi.ai.operation"] }).to eq(%w[chat draft])
      expect(client).to have_received(:messages).with(parameters: hash_including(max_tokens: 2000))
      expect(client).to have_received(:messages).with(parameters: hash_including(max_tokens: 1000))
    end

    it "preserves the existing Claude error wrapper" do
      allow(client).to receive(:messages).and_raise(Faraday::TimeoutError, "trace-secret-error-body")
      expect { claude.draft(prompt: "Hello", system: "Reply") }.to raise_error(RuntimeError, "Claude API error: trace-secret-error-body")
      expect(model_spans.first.attributes).to include("dashi.outcome" => "failed", "error.type" => "Faraday::TimeoutError")
      expect(model_spans.first.events.map(&:name)).to eq(["exception"])
      expect(model_spans.first.events.first.attributes).to include("exception.type" => "Faraday::TimeoutError")
      expect(model_spans.first.events.to_json).not_to include("trace-secret-error-body")
    end
  end
end
