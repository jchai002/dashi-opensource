# Verifies Promptfoo-to-Brain generation with stubbed Gemini HTTP and local rollback.
require "rails_helper"
require Rails.root.join("evals/customer_replies/provider")

RSpec.describe "Promptfoo Dashi provider" do
  let(:gold) { YAML.safe_load_file(Rails.root.join("evals/customer_replies/gold.yml")) }
  let(:input) do
    { business: gold.fetch("business"), question: gold.fetch("cases").first.fetch("question"),
      current_time: gold.fetch("current_time"), platform: gold.fetch("platform") }.to_json
  end
  let(:endpoint) { AI::Providers::GeminiProvider::ENDPOINT }
  let(:counts) { -> { [Business, Conversation, Message, AIUsageLog, BillingUsageEvent].map(&:count) } }
  let(:response_body) do
    { status: "completed", steps: [ { type: "model_output", content: [
      { type: "text", text: "A pedicure costs $30. [CONFIDENCE: HIGH]" }
    ] } ], usage: { total_input_tokens: 10, total_output_tokens: 10 } }.to_json
  end

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return("test-key")
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("GEMINI_API_KEY").and_return("test-key")
    config = ActiveRecord::Base.connection_db_config
    allow(config).to receive(:database).and_return("dashi_public_ai_eval")
    allow(config).to receive(:configuration_hash).and_return({ host: "127.0.0.1" })
  end

  it "sends source and question to Gemini, excludes judge context, and returns the saved answer" do
    request = stub_request(:post, endpoint).with do |req|
      body = JSON.parse(req.body)
      expect(body.fetch("model")).to eq(AI::ModelConfig::GEMINI_DM_MODEL)
      expect(body.fetch("system_instruction")).to include(gold.dig("business", "knowledge_base"))
      expect(body.fetch("input").to_json).to include("How much is a pedicure?")
      expect(req.body).not_to include("JUDGE_ONLY_SENTINEL", gold["cases"].first["reference_reply"])
      true
    end.to_return(status: 200, body: response_body)
    before_counts = counts.call

    result = call_api(input, {}, { "rubric" => "JUDGE_ONLY_SENTINEL" })

    expect(result["output"]).to eq("A pedicure costs $30.")
    expect(result.fetch("metadata")).to include("model" => AI::ModelConfig::GEMINI_DM_MODEL, "status" => "pending_approval")
    expect(result.dig("metadata", "generation_input")).to eq(JSON.parse(input))
    expect(request).to have_been_requested.once
    expect(counts.call).to eq(before_counts)
  end

  it "reports the actual fallback model" do
    stub_request(:post, endpoint).with(body: hash_including("model" => AI::ModelConfig::GEMINI_DM_MODEL))
      .to_return(status: 503, body: '{"error":{"message":"Busy"}}')
    stub_request(:post, endpoint).with(body: hash_including("model" => AI::ModelConfig::GEMINI_DEFAULT_MODEL))
      .to_return(status: 200, body: response_body)

    expect(call_api(input, {}, {}).dig("metadata", "model")).to eq(AI::ModelConfig::GEMINI_DEFAULT_MODEL)
  end

  it "returns booking answer and tool evidence as JSON without exposing judge context" do
    packet = JSON.parse(input).merge("booking" => {
      "resources" => [{ "name" => "Tammy", "service_type" => "nail tech", "duration_minutes" => 60 }], "bookings" => []
    })
    allow_any_instance_of(BookingIntentParser).to receive(:parse).and_return(nil)
    stub_request(:post, endpoint).to_return(status: 200, body: response_body)
    before_counts = counts.call

    result = call_api(packet.to_json, {}, { "rubric" => "JUDGE_ONLY_SENTINEL" })

    expect(JSON.parse(result.fetch("output"))).to eq(
      "answer" => "A pedicure costs $30.", "tool_calls" => [], "booking_params" => nil
    )
    expect(result["output"]).not_to include("JUDGE_ONLY_SENTINEL")
    expect(counts.call).to eq(before_counts)
  end

  it "returns a provider error without an answer and rolls back" do
    stub_request(:post, endpoint).to_return(status: 500, body: '{"error":{"message":"Synthetic failure"}}')
    before_counts = counts.call
    result = call_api(input, {}, {})
    expect(result.fetch("error")).to include("ApiError", "Synthetic failure")
    expect(result).not_to have_key("output")
    expect(counts.call).to eq(before_counts)
  end

  it "fails without a Gemini key instead of silently selecting a mock" do
    allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return(nil)
    expect(AI::ProviderFactory).not_to receive(:dm_provider)
    expect(call_api(input, {}, {}).fetch("error")).to include("GEMINI_API_KEY is required")
  end

  it "returns the database guard error before any model request" do
    allow(ActiveRecord::Base.connection_db_config).to receive(:database).and_return("dashi_development")
    expect(call_api(input, {}, {}).fetch("error")).to include("local dashi_public_ai_eval")
    expect(WebMock).not_to have_requested(:post, endpoint)
  end
end
