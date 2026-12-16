require "rails_helper"

RSpec.describe ContentBridge::Parser do
  let(:mock_provider) { instance_double(AI::Provider) }
  let(:parser) { described_class.new(provider: mock_provider) }

  let(:ai_response) do
    AI::Response.new(
      text: {
        title: "湾区最好吃的川菜馆",
        body: "来湾区三年终于找到一家正宗川菜！",
        hashtags: %w[湾区美食 川菜 Cupertino美食],
        author: "美食探店小王",
        media_urls: ["https://cdn.xhscdn.com/img001.jpg"]
      }.to_json,
      model: "gemini-2.5-flash-lite",
      latency_ms: 1200,
      input_tokens: 580,
      output_tokens: 350,
      cost_cents: 0.02
    )
  end

  let(:raw_data) do
    {
      "text" => "湾区最好吃的川菜馆！#湾区美食 #川菜",
      "img_urls" => ["https://cdn.xhscdn.com/img001.jpg", "https://cdn.xhscdn.com/img002.jpg"],
      "video_urls" => [],
      "meta_tags" => { "og:title" => "湾区最好吃的川菜馆" }
    }
  end

  before do
    allow(mock_provider).to receive(:draft).and_return(ai_response)
  end

  describe "#parse" do
    it "calls the AI provider with system and user prompts" do
      parser.parse(raw_data, source_platform: "xiaohongshu")

      expect(mock_provider).to have_received(:draft).with(
        prompt: a_string_including("湾区最好吃的川菜馆"),
        system: a_string_including("content parser")
      )
    end

    it "includes image URLs in the prompt" do
      parser.parse(raw_data, source_platform: "xiaohongshu")

      expect(mock_provider).to have_received(:draft).with(
        prompt: a_string_including("img001.jpg"),
        system: anything
      )
    end

    it "includes meta tags in the prompt" do
      parser.parse(raw_data, source_platform: "xiaohongshu")

      expect(mock_provider).to have_received(:draft).with(
        prompt: a_string_including("og:title"),
        system: anything
      )
    end

    it "returns a Result with parsed fields" do
      result = parser.parse(raw_data, source_platform: "xiaohongshu")

      expect(result.title).to eq("湾区最好吃的川菜馆")
      expect(result.body).to eq("来湾区三年终于找到一家正宗川菜！")
      expect(result.hashtags).to eq(%w[湾区美食 川菜 Cupertino美食])
      expect(result.author).to eq("美食探店小王")
    end

    it "returns the AI response for metric tracking" do
      result = parser.parse(raw_data, source_platform: "xiaohongshu")

      expect(result.ai_response.model).to eq("gemini-2.5-flash-lite")
      expect(result.ai_response.latency_ms).to eq(1200)
      expect(result.ai_response.cost_cents).to eq(0.02)
    end

    it "merges media URLs from AI output and raw data (deduped)" do
      result = parser.parse(raw_data, source_platform: "xiaohongshu")

      expect(result.media_urls).to contain_exactly(
        "https://cdn.xhscdn.com/img001.jpg",
        "https://cdn.xhscdn.com/img002.jpg"
      )
    end

    it "instructs AI to preserve original language" do
      parser.parse(raw_data, source_platform: "xiaohongshu")

      expect(mock_provider).to have_received(:draft).with(
        prompt: anything,
        system: a_string_including("do NOT translate")
      )
    end

    context "when AI returns markdown-fenced JSON" do
      let(:ai_response) do
        AI::Response.new(
          text: "```json\n{\"title\": \"Test\", \"body\": \"Body\", \"hashtags\": [], \"author\": \"\", \"media_urls\": []}\n```",
          model: "gemini-2.5-flash-lite",
          latency_ms: 900,
          input_tokens: 400,
          output_tokens: 200,
          cost_cents: 0.01
        )
      end

      it "strips code fences and parses correctly" do
        result = parser.parse(raw_data, source_platform: "xiaohongshu")

        expect(result.title).to eq("Test")
        expect(result.body).to eq("Body")
      end
    end

    context "when AI returns malformed response" do
      let(:ai_response) do
        AI::Response.new(
          text: "Sorry, I couldn't parse that content.",
          model: "gemini-2.5-flash-lite",
          latency_ms: 500,
          input_tokens: 300,
          output_tokens: 20,
          cost_cents: 0.005
        )
      end

      it "returns empty fields without raising" do
        result = parser.parse(raw_data, source_platform: "xiaohongshu")

        expect(result.title).to eq("")
        expect(result.body).to eq("")
        expect(result.hashtags).to eq([])
        expect(result.author).to eq("")
      end

      it "still includes raw media URLs as fallback" do
        result = parser.parse(raw_data, source_platform: "xiaohongshu")

        expect(result.media_urls).to include("https://cdn.xhscdn.com/img001.jpg")
      end
    end

    context "with minimal raw data" do
      let(:raw_data) { { "text" => "简单的帖子" } }

      it "handles missing keys gracefully" do
        result = parser.parse(raw_data, source_platform: "xiaohongshu")

        expect(result).to be_a(ContentBridge::Parser::Result)
        expect(result.title).to be_a(String)
      end
    end
  end
end
