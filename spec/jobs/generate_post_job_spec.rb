# Verifies generation orchestration and workflow spans without external AI/render calls.
require "rails_helper"

RSpec.describe GeneratePostJob, type: :job do
  let(:business) { create(:business) }
  let(:generated_post) { create(:generated_post, business: business) }

  let(:analysis_result) do
    VideoGenerator::Analyzer::Result.new(
      analyses: [ { "index" => 0, "category" => "storefront", "quality_score" => 0.85 } ],
      ai_response: AI::Response.new(
        text: "[]", model: "gemini-2.5-flash", latency_ms: 1200,
        input_tokens: 500, output_tokens: 200, cost_cents: 0.002
      )
    )
  end

  let(:music_track) { create(:music_track) }

  let(:strategy_result) do
    VideoGenerator::CreativeStrategist::Result.new(
      strategy: {
        "recent_patterns" => [ "Repeated hard mattress pain relief hooks" ],
        "avoid_phrases" => [ "湾区华人首选", "告别腰痛" ],
        "new_angle" => "Buyer education about choosing firm mattress support",
        "why_distinct" => "Recent posts were direct ad claims",
        "title_direction" => "Question or checklist hook",
        "caption_outline" => [ "Open with confusion", "Give selection points", "Soft CTA" ],
        "tone_notes" => "Useful Xiaohongshu tone",
        "distinctness_rules" => [ "Do not repeat the title in the caption" ]
      },
      ai_response: AI::Response.new(
        text: "{}", model: "gemini-2.5-flash", latency_ms: 600,
        input_tokens: 300, output_tokens: 120, cost_cents: 0.001
      )
    )
  end

  let(:plan_result) do
    VideoGenerator::Planner::Result.new(
      video_spec: {
        "slides" => [ { "type" => "single", "photo_index" => 0, "duration_sec" => 4 } ],
        "caption" => "Generated caption",
        "hashtags" => [ "food" ],
        "music_track_id" => music_track.id
      },
      ai_response: AI::Response.new(
        text: "{}", model: "gemini-2.5-flash", latency_ms: 1500,
        input_tokens: 800, output_tokens: 400, cost_cents: 0.001
      )
    )
  end

  let(:mock_analyzer) { instance_double(VideoGenerator::Analyzer) }
  let(:mock_strategist) { instance_double(VideoGenerator::CreativeStrategist) }
  let(:mock_planner) { instance_double(VideoGenerator::Planner) }
  let(:mock_video_renderer) { instance_double(VideoGenerator::Renderer) }

  before do
    allow(VideoGenerator::Analyzer).to receive(:new).and_return(mock_analyzer)
    allow(VideoGenerator::CreativeStrategist).to receive(:new).and_return(mock_strategist)
    allow(VideoGenerator::Planner).to receive(:new).and_return(mock_planner)
    allow(VideoGenerator::Renderer).to receive(:new).and_return(mock_video_renderer)
    allow(mock_analyzer).to receive(:analyze).and_return(analysis_result)
    allow(mock_analyzer).to receive(:analyze_media_items).and_return(analysis_result)
    allow(mock_strategist).to receive(:analyze).and_return(strategy_result)
    allow(mock_planner).to receive(:plan).and_return(plan_result)
    allow(mock_video_renderer).to receive(:render).and_return(true)
    allow(AI::UsageLogger).to receive(:log)
    # Stub photos check, Turbo broadcast, and renderer so job runs without real attachments
    allow_any_instance_of(GeneratedPost).to receive_message_chain(:photos, :none?).and_return(false)
    allow_any_instance_of(GeneratedPost).to receive_message_chain(:photos, :size).and_return(1)
    allow_any_instance_of(GeneratedPost).to receive(:broadcast_to_list)
  end

  describe "#perform" do
    context "workflow telemetry" do
      before do
        require "opentelemetry/sdk"
        require "opentelemetry/sdk/trace/export/in_memory_span_exporter"
        @exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
        @provider = OpenTelemetry::SDK::Trace::TracerProvider.new
        @provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(@exporter))
        allow(OpenTelemetry).to receive(:tracer_provider).and_return(@provider)
      end

      after { @provider.shutdown }

      it "connects all four stages without duplicating provider usage or recording content" do
        GeneratePostJob.perform_now(generated_post.id)
        spans = @exporter.finished_spans
        root = spans.find { |span| span.name == "generate_post" }
        stages = spans.reject { |span| span == root }

        expect(stages.map(&:name)).to eq(%w[generate_post.analyze generate_post.strategy generate_post.plan generate_post.render])
        expect(stages.map(&:parent_span_id).uniq).to eq([root.span_id])
        expect(root.attributes).to include("dashi.post.id" => generated_post.id, "dashi.post.status" => "ready")
        expect(stages.flat_map { |stage| stage.attributes.keys }).not_to include("gen_ai.usage.input_tokens", "gen_ai.usage.output_tokens", "dashi.ai.estimated_cost_cents")
        expect(stages.map(&:attributes).to_json).not_to include("Generated caption", business.knowledge_base)
      end

      it "marks false renderer results as errors without changing job failure behavior" do
        allow(mock_video_renderer).to receive(:render).and_return(false)
        GeneratePostJob.perform_now(generated_post.id)

        root, render = %w[generate_post generate_post.render].map { |name| @exporter.finished_spans.find { |span| span.name == name } }
        expect(root.status.code).to eq(OpenTelemetry::Trace::Status::ERROR)
        expect(render.status.code).to eq(OpenTelemetry::Trace::Status::ERROR)
        expect(render.attributes["dashi.outcome"]).to eq("failed")
        expect(generated_post.reload).to be_failed
      end

      it "records the failing stage and preserves exceptions" do
        allow(mock_strategist).to receive(:analyze).and_raise("synthetic strategy failure")
        expect { GeneratePostJob.perform_now(generated_post.id) }.to raise_error("synthetic strategy failure")

        failed = @exporter.finished_spans.select { |span| span.status.code == OpenTelemetry::Trace::Status::ERROR }
        expect(failed.map(&:name)).to contain_exactly("generate_post.strategy", "generate_post")
        expect(@exporter.finished_spans.map(&:name)).not_to include("generate_post.plan", "generate_post.render")
      end

      it "exposes incomplete analysis as degraded even if the pipeline finishes ready" do
        analysis_result.analyses.clear
        GeneratePostJob.perform_now(generated_post.id)

        analysis = @exporter.finished_spans.find { |span| span.name == "generate_post.analyze" }
        expect(analysis.attributes).to include("dashi.outcome" => "degraded", "dashi.photos.requested" => 1, "dashi.photos.analyzed" => 0)
        expect(analysis.events.map(&:name)).to include("analysis.incomplete")
        expect(generated_post.reload).to be_ready
      end

      it "records a skipped job without creating stage spans" do
        generated_post.ready!
        GeneratePostJob.perform_now(generated_post.id)
        expect(@exporter.finished_spans.map(&:name)).to eq(["generate_post"])
        expect(@exporter.finished_spans.first.attributes["dashi.outcome"]).to eq("skipped")
      end
    end

    it "runs the analyze → plan pipeline with legacy photos" do
      GeneratePostJob.perform_now(generated_post.id)

      expect(mock_analyzer).to have_received(:analyze)
      expect(mock_strategist).to have_received(:analyze)
      expect(mock_planner).to have_received(:plan)
    end

    it "stores analysis results on the record" do
      GeneratePostJob.perform_now(generated_post.id)
      generated_post.reload

      expect(generated_post.photo_analysis).to be_an(Array)
      expect(generated_post.photo_analysis.first["category"]).to eq("storefront")
    end

    it "stores the content spec, post_body, and hashtags" do
      GeneratePostJob.perform_now(generated_post.id)
      generated_post.reload

      expect(generated_post.content_spec["slides"]).to be_present
      expect(generated_post.post_body).to eq("Generated caption")
      expect(generated_post.hashtags).to eq([ "food" ])
      expect(generated_post.music_track).to eq(music_track)
    end

    it "marks the post as ready when rendering succeeds" do
      GeneratePostJob.perform_now(generated_post.id)
      generated_post.reload

      expect(generated_post.status).to eq("ready")
    end

    it "accumulates AI costs from analysis, strategy, and planning" do
      GeneratePostJob.perform_now(generated_post.id)
      generated_post.reload

      expect(generated_post.ai_cost_cents).to eq(0.004)
    end

    it "logs AI usage for analysis, strategy, and planning steps" do
      GeneratePostJob.perform_now(generated_post.id)

      expect(AI::UsageLogger).to have_received(:log).exactly(3).times
    end

    it "passes recent posts to the strategist and the strategy to the planner" do
      create(:generated_post,
        business: business,
        platform: "xiaohongshu",
        content_type: :photo_post,
        status: :ready,
        title: "湾区华人首选硬床垫",
        post_body: "告别腰痛，工厂直供品质看得到。",
        hashtags: %w[湾区床垫 硬床垫])

      GeneratePostJob.perform_now(generated_post.id)

      expect(mock_strategist).to have_received(:analyze).with(
        hash_including(
          recent_posts: contain_exactly(hash_including(
            "title" => "湾区华人首选硬床垫",
            "caption" => "告别腰痛，工厂直供品质看得到。",
            "hashtags" => %w[湾区床垫 硬床垫]
          ))
        )
      )
      expect(mock_planner).to have_received(:plan).with(
        hash_including(creative_strategy: strategy_result.strategy)
      )
    end

    it "guards against non-analyzing status" do
      generated_post.update!(status: :ready)

      GeneratePostJob.perform_now(generated_post.id)

      expect(mock_analyzer).not_to have_received(:analyze)
    end

    it "marks as failed on error" do
      allow(mock_analyzer).to receive(:analyze).and_raise(RuntimeError, "API error")

      expect {
        GeneratePostJob.perform_now(generated_post.id)
      }.to raise_error(RuntimeError, "API error")

      generated_post.reload
      expect(generated_post.status).to eq("failed")
    end

    context "with media items" do
      let(:media_item) { create(:media_item, business: business) }
      let(:generated_post) { create(:generated_post, business: business) }

      before do
        generated_post.post_media_items.create!(media_item: media_item, position: 0)
      end

      it "uses analyze_media_items instead of analyze" do
        GeneratePostJob.perform_now(generated_post.id)

        expect(mock_analyzer).to have_received(:analyze_media_items)
        expect(mock_analyzer).not_to have_received(:analyze)
      end
    end

    context "with owner feedback" do
      let(:generated_post) do
        create(:generated_post, business: business, owner_feedback: "make it shorter")
      end

      it "passes feedback to planner" do
        GeneratePostJob.perform_now(generated_post.id)

        expect(mock_planner).to have_received(:plan).with(
          hash_including(feedback: "make it shorter")
        )
      end
    end

    context "with user_prompt" do
      let(:generated_post) do
        create(:generated_post, business: business,
               user_prompt: "Focus on desserts")
      end

      it "passes user_prompt to planner" do
        GeneratePostJob.perform_now(generated_post.id)

        expect(mock_planner).to have_received(:plan).with(
          hash_including(user_prompt: "Focus on desserts")
        )
      end
    end

    context "photo_post content type" do
      let(:generated_post) do
        create(:generated_post, :photo_post, business: business)
      end
      let(:mock_photo_renderer) { instance_double(ContentGenerator::PhotoPostRenderer) }

      before do
        allow(ContentGenerator::PhotoPostRenderer).to receive(:new).and_return(mock_photo_renderer)
        allow(mock_photo_renderer).to receive(:render).and_return(true)
      end

      it "uses the photo post renderer" do
        GeneratePostJob.perform_now(generated_post.id)

        expect(mock_photo_renderer).to have_received(:render)
      end
    end
  end
end
