require "rails_helper"

RSpec.describe VideoGenerator::CreativeStrategist do
  let(:business) { create(:business, knowledge_base: "We sell firm mattresses for Bay Area families.") }
  let(:mock_provider) { instance_double(AI::Provider) }
  let(:strategist) { described_class.new(provider: mock_provider) }

  let(:photo_analysis) do
    [
      { "index" => 0, "category" => "product", "subject" => "firm mattress display" }
    ]
  end

  let(:recent_posts) do
    [
      {
        "title" => "湾区华人首选硬床垫",
        "caption" => "告别腰痛，工厂直供品质看得到。",
        "hashtags" => %w[湾区床垫 硬床垫]
      }
    ]
  end

  let(:strategy_json) do
    {
      "recent_patterns" => [ "Hard mattress pain relief hook" ],
      "avoid_phrases" => [ "湾区华人首选", "告别腰痛" ],
      "new_angle" => "Teach how to choose support level",
      "why_distinct" => "Recent posts used direct ad slogans",
      "title_direction" => "Buyer checklist hook",
      "caption_outline" => [ "Common confusion", "Selection tips", "Soft store CTA" ],
      "tone_notes" => "Useful Xiaohongshu tone",
      "distinctness_rules" => [ "Do not repeat the title in the caption" ]
    }.to_json
  end

  let(:ai_response) do
    AI::Response.new(
      text: strategy_json,
      model: "gemini-2.5-flash",
      latency_ms: 500,
      input_tokens: 300,
      output_tokens: 120,
      cost_cents: 0.001
    )
  end

  before do
    allow(mock_provider).to receive(:json_draft).and_return(ai_response)
  end

  it "asks the provider for a compact strategy using recent posts" do
    strategist.analyze(
      photo_analysis: photo_analysis,
      business: business,
      platform: "xiaohongshu",
      content_type: "photo_post",
      recent_posts: recent_posts
    )

    expect(mock_provider).to have_received(:json_draft).with(
      prompt: a_string_including("湾区华人首选硬床垫").and(a_string_including("firm mattresses")),
      system: a_string_including("Do NOT write the final title"),
      max_tokens: described_class::MAX_TOKENS,
      schema: described_class::STRATEGY_SCHEMA
    )
  end

  it "returns normalized strategy JSON" do
    result = strategist.analyze(
      photo_analysis: photo_analysis,
      business: business,
      platform: "xiaohongshu",
      content_type: "photo_post",
      recent_posts: recent_posts
    )

    expect(result.strategy["new_angle"]).to eq("Teach how to choose support level")
    expect(result.strategy["avoid_phrases"]).to include("告别腰痛")
    expect(result.ai_response).to eq(ai_response)
  end

  it "retries once when the strategy JSON is malformed" do
    malformed_response = AI::Response.new(text: '{"new_angle": "unfinished', model: "test",
      latency_ms: 100, input_tokens: 10, output_tokens: 5, cost_cents: 0.001)
    retry_response = AI::Response.new(text: strategy_json, model: "test",
      latency_ms: 200, input_tokens: 20, output_tokens: 10, cost_cents: 0.002)

    allow(mock_provider).to receive(:json_draft).and_return(malformed_response, retry_response)

    result = strategist.analyze(
      photo_analysis: photo_analysis,
      business: business,
      platform: "xiaohongshu",
      content_type: "photo_post",
      recent_posts: recent_posts
    )

    expect(mock_provider).to have_received(:json_draft).twice
    expect(result.strategy["new_angle"]).to eq("Teach how to choose support level")
    expect(result.ai_response.input_tokens).to eq(30)
    expect(result.ai_response.output_tokens).to eq(15)
    expect(result.ai_response.cost_cents).to eq(0.003)
  end

  it "raises when the structured retry is still invalid JSON" do
    allow(mock_provider).to receive(:json_draft).and_return(
      AI::Response.new(text: "broken", model: "test", latency_ms: 0,
        input_tokens: 0, output_tokens: 0, cost_cents: 0),
      AI::Response.new(text: "still broken", model: "test", latency_ms: 0,
        input_tokens: 0, output_tokens: 0, cost_cents: 0)
    )

    expect {
      strategist.analyze(
        photo_analysis: photo_analysis,
        business: business,
        platform: "xiaohongshu",
        content_type: "photo_post",
        recent_posts: recent_posts
      )
    }.to raise_error(/Failed to parse AI creative strategy/)

    expect(mock_provider).to have_received(:json_draft).twice
  end
end
