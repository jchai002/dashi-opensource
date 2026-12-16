require "rails_helper"

RSpec.describe VideoGenerator::Planner do
  let(:business) { create(:business) }
  let(:mock_provider) { instance_double(AI::Provider) }
  let(:planner) { described_class.new(provider: mock_provider) }

  let(:photo_analysis) do
    [
      { "index" => 0, "category" => "storefront", "subject" => "exterior", "quality_score" => 0.85 },
      { "index" => 1, "category" => "food_closeup", "subject" => "ramen", "quality_score" => 0.92 }
    ]
  end

  let(:plan_json) do
    {
      "slides" => [
        { "type" => "single", "photo_index" => 0, "duration_sec" => 4, "animation" => "ken_burns_zoom_in" },
        { "type" => "single", "photo_index" => 1, "duration_sec" => 3, "animation" => "fade_in" }
      ],
      "music" => "upbeat_cafe",
      "aspect_ratio" => "9:16",
      "caption" => "Test caption",
      "hashtags" => [ "food", "ramen" ],
      "platform" => "xiaohongshu",
      "transition" => "crossfade"
    }.to_json
  end

  let(:ai_response) do
    AI::Response.new(
      text: plan_json,
      model: "gemini-2.5-flash",
      latency_ms: 1500,
      input_tokens: 800,
      output_tokens: 400,
      cost_cents: 0.001
    )
  end

  before do
    allow(mock_provider).to receive(:draft).and_return(ai_response)
  end

  describe "#plan" do
    it "calls the AI provider with photo analysis and platform context" do
      planner.plan(photo_analysis: photo_analysis, business: business, platform: "xiaohongshu")

      expect(mock_provider).to have_received(:draft).with(
        prompt: a_string_including("analyzed photos"),
        system: a_string_including("小红书")
          .and(a_string_including("xhs_cover_yellow"))
          .and(a_string_including("Avoid small light-colored Chinese text")),
        max_tokens: 8000
      )
    end

    it "returns parsed video spec" do
      result = planner.plan(photo_analysis: photo_analysis, business: business, platform: "xiaohongshu")

      expect(result.video_spec["slides"]).to be_an(Array)
      expect(result.video_spec["slides"].length).to eq(2)
      expect(result.video_spec["caption"]).to eq("Test caption")
      expect(result.video_spec).not_to have_key("music")
    end

    it "includes business KB in system prompt" do
      planner.plan(photo_analysis: photo_analysis, business: business, platform: "instagram")

      expect(mock_provider).to have_received(:draft).with(
        prompt: anything,
        system: a_string_including(business.name),
        max_tokens: 8000
      )
    end

    context "with feedback and previous spec" do
      it "includes feedback in the prompt" do
        previous_spec = { "slides" => [ { "type" => "single" } ] }
        planner.plan(photo_analysis: photo_analysis, business: business,
                     platform: "xiaohongshu", feedback: "make it shorter",
                     previous_spec: previous_spec)

        expect(mock_provider).to have_received(:draft).with(
          prompt: a_string_including("make it shorter"),
          system: anything,
          max_tokens: 8000
        )
      end
    end

    context "with feedback" do
      let(:previous_spec) { { "slides" => [ { "type" => "single" } ] } }

      it "includes feedback and previous spec in the prompt" do
        planner.plan(photo_analysis: photo_analysis, business: business,
                     platform: "xiaohongshu", feedback: "make it shorter",
                     previous_spec: previous_spec)

        expect(mock_provider).to have_received(:draft).with(
          prompt: a_string_including("make it shorter").and(a_string_including("REVISION")),
          system: anything,
          max_tokens: 8000
        )
      end
    end

    it "raises on invalid JSON" do
      allow(mock_provider).to receive(:draft).and_return(
        AI::Response.new(text: "broken", model: "test", latency_ms: 0,
                         input_tokens: 0, output_tokens: 0, cost_cents: 0)
      )

      expect {
        planner.plan(photo_analysis: photo_analysis, business: business, platform: "instagram")
      }.to raise_error(/Failed to parse AI video plan/)
    end

    context "with user_prompt" do
      it "includes user prompt in the request" do
        planner.plan(photo_analysis: photo_analysis, business: business,
                     platform: "instagram", user_prompt: "Focus on desserts")

        expect(mock_provider).to have_received(:draft).with(
          prompt: a_string_including("Focus on desserts"),
          system: anything,
          max_tokens: 8000
        )
      end
    end

    context "with creative_strategy" do
      let(:creative_strategy) do
        {
          "recent_patterns" => [ "Repeated mattress pain relief hook" ],
          "avoid_phrases" => [ "告别腰痛" ],
          "new_angle" => "Buyer education"
        }
      end

      it "includes the strategy in the request and stores it in the spec" do
        result = planner.plan(photo_analysis: photo_analysis, business: business,
                              platform: "xiaohongshu",
                              creative_strategy: creative_strategy)

        expect(mock_provider).to have_received(:draft).with(
          prompt: a_string_including("Buyer education").and(a_string_including("告别腰痛")),
          system: a_string_including("creative_strategy"),
          max_tokens: 8000
        )
        expect(result.video_spec["creative_strategy"]).to eq(creative_strategy)
      end
    end
  end
end
