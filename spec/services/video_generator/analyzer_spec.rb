require "rails_helper"

RSpec.describe VideoGenerator::Analyzer do
  let(:business) { create(:business) }
  let(:mock_provider) { instance_double(AI::Providers::GeminiProvider) }
  let(:analyzer) { described_class.new(provider: mock_provider) }

  let(:ai_response) do
    AI::Response.new(
      text: '[{"index":0,"category":"storefront","subject":"exterior shot","quality_score":0.85,"colors":["warm","red"],"orientation":"landscape","text_overlay_safe":true,"notes":"good shot"}]',
      model: "gemini-2.5-flash",
      latency_ms: 1200,
      input_tokens: 500,
      output_tokens: 200,
      cost_cents: 0.002
    )
  end

  before do
    allow(mock_provider).to receive(:draft).and_return(ai_response)
  end

  describe "#analyze" do
    let(:photo_data) { "fake image bytes" }
    let(:blob) { double("blob", download: photo_data, content_type: "image/jpeg") }
    let(:photos) do
      [double("photo", blob: blob, filename: double(to_s: "photo_0.jpg"), content_type: "image/jpeg")]
    end

    it "calls the AI provider with photo descriptions and inline images" do
      analyzer.analyze(photos)

      expect(mock_provider).to have_received(:draft).with(
        prompt: a_string_including("Photo 0"),
        system: a_string_including("photo analyst"),
        max_tokens: 4000,
        images: [{ data: Base64.strict_encode64(photo_data), mime_type: "image/jpeg" }]
      )
    end

    it "returns parsed analysis and ai_response" do
      result = analyzer.analyze(photos)

      expect(result.analyses).to be_an(Array)
      expect(result.analyses.first["category"]).to eq("storefront")
      expect(result.analyses.first["quality_score"]).to eq(0.85)
      expect(result.ai_response).to eq(ai_response)
    end

    it "handles invalid JSON gracefully" do
      allow(mock_provider).to receive(:draft).and_return(
        AI::Response.new(text: "not json", model: "test", latency_ms: 0,
                         input_tokens: 0, output_tokens: 0, cost_cents: 0)
      )

      result = analyzer.analyze(photos)
      expect(result.analyses).to eq([])
    end

    it "skips photos that fail to download" do
      bad_blob = double("bad_blob")
      allow(bad_blob).to receive(:download).and_raise(StandardError, "network error")
      bad_photo = double("bad_photo", blob: bad_blob, filename: double(to_s: "bad.jpg"), content_type: "image/jpeg")

      analyzer.analyze([bad_photo] + photos)

      expect(mock_provider).to have_received(:draft).with(
        hash_including(images: [{ data: Base64.strict_encode64(photo_data), mime_type: "image/jpeg" }])
      )
    end
  end

  describe "#analyze_media_items" do
    let(:business) { create(:business) }

    it "uses cached analysis when available" do
      item = create(:media_item, :analyzed, business: business)

      result = analyzer.analyze_media_items([item])

      expect(mock_provider).not_to have_received(:draft)
      expect(result.analyses.first["index"]).to eq(0)
      expect(result.analyses.first["category"]).to eq("food_closeup")
      expect(result.ai_response.model).to eq("cached")
    end

    it "calls AI for unanalyzed items and caches the result" do
      item = create(:media_item, business: business)

      result = analyzer.analyze_media_items([item])

      expect(mock_provider).to have_received(:draft)
      expect(result.analyses).to be_present
      item.reload
      expect(item.analyzed_at).to be_present
      expect(item.ai_analysis).to be_present
    end

    it "mixes cached and fresh analyses correctly" do
      cached_item = create(:media_item, :analyzed, business: business)
      fresh_item = create(:media_item, business: business)

      result = analyzer.analyze_media_items([cached_item, fresh_item])

      expect(mock_provider).to have_received(:draft).once
      expect(result.analyses.size).to eq(2)
      expect(result.analyses.map { |a| a["index"] }).to eq([0, 1])
    end
  end
end
