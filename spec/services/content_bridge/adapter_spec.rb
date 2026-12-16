require "rails_helper"

RSpec.describe ContentBridge::Adapter do
  let(:mock_provider) { instance_double(AI::Provider) }
  let(:adapter) { described_class.new(provider: mock_provider) }
  let(:business) { create(:business) }

  let(:ai_response) do
    AI::Response.new(
      text: {
        text: "Best Sichuan food in the Bay Area! The twice-cooked pork is incredible.",
        hashtags: %w[BayAreaFood SichuanCuisine CupertinoEats]
      }.to_json,
      model: "gemini-2.5-flash-lite",
      latency_ms: 900,
      input_tokens: 400,
      output_tokens: 250,
      cost_cents: 0.014
    )
  end

  let(:parsed_content) do
    {
      "title" => "湾区最好吃的川菜馆",
      "body" => "来湾区三年终于找到一家正宗川菜！",
      "hashtags" => %w[湾区美食 川菜 Cupertino美食],
      "author" => "美食探店小王"
    }
  end

  before do
    allow(mock_provider).to receive(:draft).and_return(ai_response)
  end

  describe "#adapt" do
    it "calls the AI provider with system and user prompts" do
      adapter.adapt(parsed_content, target_platform: "facebook", business: business)

      expect(mock_provider).to have_received(:draft).with(
        prompt: a_string_including("湾区最好吃的川菜馆"),
        system: a_string_including("Facebook")
      )
    end

    it "includes the business knowledge base in the system prompt" do
      adapter.adapt(parsed_content, target_platform: "facebook", business: business)

      expect(mock_provider).to have_received(:draft).with(
        prompt: anything,
        system: a_string_including(business.knowledge_base)
      )
    end

    it "includes original hashtags in the user prompt" do
      adapter.adapt(parsed_content, target_platform: "facebook", business: business)

      expect(mock_provider).to have_received(:draft).with(
        prompt: a_string_including("湾区美食"),
        system: anything
      )
    end

    it "returns a Result with adapted fields" do
      result = adapter.adapt(parsed_content, target_platform: "facebook", business: business)

      expect(result.post_body).to eq("Best Sichuan food in the Bay Area! The twice-cooked pork is incredible.")
      expect(result.hashtags).to eq(%w[BayAreaFood SichuanCuisine CupertinoEats])
    end

    it "returns the AI response for metric tracking" do
      result = adapter.adapt(parsed_content, target_platform: "facebook", business: business)

      expect(result.ai_response.model).to eq("gemini-2.5-flash-lite")
      expect(result.ai_response.latency_ms).to eq(900)
      expect(result.ai_response.cost_cents).to eq(0.014)
    end

    %w[facebook instagram tiktok].each do |platform|
      it "uses #{platform}-specific guidelines in system prompt" do
        adapter.adapt(parsed_content, target_platform: platform, business: business)

        expected_keyword = case platform
        when "facebook" then "narrative"
        when "instagram" then "visual-first"
        when "tiktok" then "punchy"
        end

        expect(mock_provider).to have_received(:draft).with(
          prompt: anything,
          system: a_string_including(expected_keyword)
        )
      end
    end

    context "when AI returns markdown-fenced JSON" do
      let(:ai_response) do
        AI::Response.new(
          text: "```json\n{\"text\": \"Adapted post\", \"hashtags\": [\"food\"]}\n```",
          model: "gemini-2.5-flash-lite",
          latency_ms: 800,
          input_tokens: 300,
          output_tokens: 100,
          cost_cents: 0.01
        )
      end

      it "strips code fences and parses correctly" do
        result = adapter.adapt(parsed_content, target_platform: "facebook", business: business)

        expect(result.post_body).to eq("Adapted post")
        expect(result.hashtags).to eq(["food"])
      end
    end

    context "when AI returns malformed response" do
      let(:ai_response) do
        AI::Response.new(
          text: "I couldn't adapt this content.",
          model: "gemini-2.5-flash-lite",
          latency_ms: 500,
          input_tokens: 300,
          output_tokens: 20,
          cost_cents: 0.005
        )
      end

      it "returns empty fields without raising" do
        result = adapter.adapt(parsed_content, target_platform: "facebook", business: business)

        expect(result.post_body).to eq("")
        expect(result.hashtags).to eq([])
      end
    end

    context "with minimal parsed content" do
      let(:parsed_content) { { "body" => "Simple post" } }

      it "handles missing keys gracefully" do
        result = adapter.adapt(parsed_content, target_platform: "tiktok", business: business)

        expect(result).to be_a(ContentBridge::Adapter::Result)
      end
    end
  end
end
