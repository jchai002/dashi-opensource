require "rails_helper"

RSpec.describe AdaptContentJob, type: :job do
  let(:item) { create(:cross_post, :parsed) }

  let(:adapter_result) do
    ContentBridge::Adapter::Result.new(
      post_body: "Best Sichuan food in the Bay Area!",
      hashtags: %w[BayAreaFood SichuanCuisine],
      ai_response: AI::Response.new(
        text: "{}",
        model: "gemini-2.5-flash-lite",
        latency_ms: 900,
        input_tokens: 400,
        output_tokens: 250,
        cost_cents: 0.014
      )
    )
  end

  let(:mock_adapter) { instance_double(ContentBridge::Adapter) }

  before do
    allow(ContentBridge::Adapter).to receive(:new).and_return(mock_adapter)
    allow(mock_adapter).to receive(:adapt).and_return(adapter_result)
  end

  it "calls Adapter with parsed content, target platform, and business" do
    AdaptContentJob.perform_now(item.id, "facebook")

    expect(mock_adapter).to have_received(:adapt).with(
      item.parsed_content,
      target_platform: "facebook",
      business: item.business
    )
  end

  it "creates a ContentAdaptation with adapted text and AI metrics" do
    AdaptContentJob.perform_now(item.id, "facebook")

    adaptation = item.content_adaptations.find_by(target_platform: "facebook")
    expect(adaptation).to be_ready
    expect(adaptation.post_body).to eq("Best Sichuan food in the Bay Area!")
    expect(adaptation.hashtags).to eq(%w[BayAreaFood SichuanCuisine])
    expect(adaptation.ai_provider).to eq("gemini-2.5-flash-lite")
    expect(adaptation.ai_latency_ms).to eq(900)
    expect(adaptation.ai_cost_cents).to eq(0.014)
  end

  it "updates an existing adaptation instead of creating a duplicate" do
    existing = create(:content_adaptation, cross_post: item, target_platform: "facebook")

    AdaptContentJob.perform_now(item.id, "facebook")

    expect(item.content_adaptations.where(target_platform: "facebook").count).to eq(1)
    expect(existing.reload).to be_ready
    expect(existing.post_body).to eq("Best Sichuan food in the Bay Area!")
  end

  it "does nothing if item is not parsed" do
    pending_item = create(:cross_post, status: :pending)

    AdaptContentJob.perform_now(pending_item.id, "facebook")

    expect(mock_adapter).not_to have_received(:adapt)
    expect(pending_item.content_adaptations.count).to eq(0)
  end

  it "marks adaptation as failed when adapter raises" do
    allow(mock_adapter).to receive(:adapt).and_raise(RuntimeError, "API error")

    expect { AdaptContentJob.perform_now(item.id, "facebook") }.to raise_error(RuntimeError, "API error")

    adaptation = item.content_adaptations.find_by(target_platform: "facebook")
    expect(adaptation).to be_failed
  end

  it "works for different target platforms" do
    AdaptContentJob.perform_now(item.id, "tiktok")

    adaptation = item.content_adaptations.find_by(target_platform: "tiktok")
    expect(adaptation).to be_ready
  end
end
