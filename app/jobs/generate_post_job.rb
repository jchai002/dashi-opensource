# Orchestrates the full content generation pipeline for a GeneratedPost record:
# 1. Analyze photos (AI vision) → store analysis, cache on media_items
# 2. Analyze recent post text (AI) → choose a distinct creative strategy
# 3. Plan composition (AI) → store spec, post_body, hashtags
# 4. Render output:
#    - slideshow → Remotion video renderer → attach MP4
#    - photo_post → PhotoPostRenderer (Remotion stills) → attach output images
#
# Photos come from the media library via post_media_items join. Cached analysis
# on media_items is reused — only new photos get sent to the vision API.
#
# Each step updates the record status so the dashboard can show progress
# via Turbo Streams. If rendering is not available, stops at planning step
# and marks as ready.
class GeneratePostJob < ApplicationJob
  queue_as :default

  RECENT_POST_LIMIT = 10

  def perform(generated_post_id)
    Telemetry::Tracing.in_span("generate_post", attributes: { "dashi.post.id" => generated_post_id }) do |span|
      generate(generated_post_id, span)
    end
  end

  private

  def generate(generated_post_id, span)
    post = GeneratedPost.find(generated_post_id)
    span.set_attribute("dashi.business.id", post.business_id)
    span.set_attribute("dashi.post.platform", post.platform)
    span.set_attribute("dashi.post.content_type", post.content_type)
    unless post.analyzing?
      span.set_attribute("dashi.outcome", "skipped")
      return
    end

    # Prefer media items (new flow); fall back to legacy direct photos
    media_items = post.media_items.to_a
    has_media = media_items.any?

    if !has_media && post.photos.none?
      post.failed!
      span.status = OpenTelemetry::Trace::Status.error("No source photos")
      Rails.logger.error("[GeneratePostJob] GeneratedPost #{post.id} has no photos — marking as failed")
      return
    end

    # Step 1: Analyze photos with vision AI
    analyzer = VideoGenerator::Analyzer.new
    analysis_result = trace_stage("analyze") do |stage|
      result = has_media ? analyzer.analyze_media_items(media_items) : analyzer.analyze(post.photos)
      expected_count = has_media ? media_items.size : post.photos.size
      analysis_count = result.analyses.is_a?(Array) ? result.analyses.size : 0
      stage.set_attribute("dashi.photos.requested", expected_count)
      stage.set_attribute("dashi.photos.analyzed", analysis_count)
      stage.set_attribute("dashi.analysis.cached", result.ai_response.model == "cached")
      Telemetry::Tracing.degraded("analysis.incomplete") if analysis_count < expected_count
      result
    end

    # Only log AI usage if an actual API call was made (not fully cached)
    if analysis_result.ai_response.model != "cached"
      AI::UsageLogger.log(business: post.business, caller: "video_generator.analyze", response: analysis_result.ai_response)
    end

    post.update!(
      photo_analysis: analysis_result.analyses,
      ai_provider: analysis_result.ai_response.model,
      ai_latency_ms: analysis_result.ai_response.latency_ms,
      ai_input_tokens: analysis_result.ai_response.input_tokens,
      ai_output_tokens: analysis_result.ai_response.output_tokens,
      ai_cost_cents: analysis_result.ai_response.cost_cents,
      status: :planning
    )

    # Step 2a: Analyze recent post text and choose a fresh creative direction.
    strategist = VideoGenerator::CreativeStrategist.new
    strategy_result = trace_stage("strategy") do
      result = strategist.analyze(
        photo_analysis: analysis_result.analyses,
        business: post.business,
        platform: post.platform,
        content_type: post.content_type,
        recent_posts: recent_posts_for(post),
        feedback: post.owner_feedback,
        previous_spec: post.owner_feedback.present? ? post.content_spec : nil,
        user_prompt: post.user_prompt
      )
      result
    end
    AI::UsageLogger.log(business: post.business, caller: "video_generator.strategy", response: strategy_result.ai_response)

    # Step 2: Plan composition (with optional feedback and user prompt)
    planner = VideoGenerator::Planner.new
    plan_result = trace_stage("plan") do |stage|
      result = planner.plan(
        photo_analysis: analysis_result.analyses,
        business: post.business,
        platform: post.platform,
        content_type: post.content_type,
        feedback: post.owner_feedback,
        previous_spec: post.owner_feedback.present? ? post.content_spec : nil,
        user_prompt: post.user_prompt,
        creative_strategy: strategy_result.strategy
      )
      stage.set_attribute("dashi.slides.count", Array(result.video_spec["slides"]).size)
      result
    end
    AI::UsageLogger.log(business: post.business, caller: "video_generator.plan", response: plan_result.ai_response)

    # Accumulate AI costs from analysis, strategy, and planning steps
    total_cost = (post.ai_cost_cents || 0) +
      (strategy_result.ai_response&.cost_cents || 0) +
      (plan_result.ai_response&.cost_cents || 0)
    total_tokens_in = (post.ai_input_tokens || 0) +
      (strategy_result.ai_response&.input_tokens || 0) +
      (plan_result.ai_response&.input_tokens || 0)
    total_tokens_out = (post.ai_output_tokens || 0) +
      (strategy_result.ai_response&.output_tokens || 0) +
      (plan_result.ai_response&.output_tokens || 0)

    post.update!(
      content_spec: plan_result.video_spec,
      post_body: plan_result.video_spec["caption"],
      hashtags: Array(plan_result.video_spec["hashtags"]),
      title: plan_result.video_spec["title"].presence || post.title,
      music_track_id: plan_result.video_spec["music_track_id"],
      ai_cost_cents: total_cost,
      ai_input_tokens: total_tokens_in,
      ai_output_tokens: total_tokens_out,
      status: :rendering
    )

    # Step 3: Render output via Remotion Lambda
    if post.slideshow?
      renderer = VideoGenerator::Renderer.new
      success = trace_stage("render") { renderer.render(post) }
      post.update!(status: success ? :ready : :failed)
    elsif post.photo_post?
      renderer = ContentGenerator::PhotoPostRenderer.new
      success = trace_stage("render") { renderer.render(post) }
      post.update!(status: success ? :ready : :failed)
    else
      # No renderer yet — mark as ready with just the plan
      post.update!(status: :ready)
    end
  rescue => e
    # Mark failure and re-raise for the queue's failure reporting; this job
    # does not configure automatic retries or resume from persisted stages.
    post&.failed! if post&.persisted? && !post&.failed?
    raise
  ensure
    if post
      span.set_attribute("dashi.post.status", post.status)
      span.status = OpenTelemetry::Trace::Status.error("Post generation failed") if post.failed?
    end
  end

  def trace_stage(name)
    Telemetry::Tracing.in_span("generate_post.#{name}", attributes: { "dashi.outcome" => "success" }) do |span|
      result = yield span
      if result == false
        span.set_attribute("dashi.outcome", "failed")
        span.status = OpenTelemetry::Trace::Status.error("Stage returned failure")
      end
      result
    rescue StandardError
      span.set_attribute("dashi.outcome", "failed")
      raise
    end
  end

  def recent_posts_for(post)
    post.business.generated_posts
      .where(platform: post.platform)
      .where(status: [ GeneratedPost.statuses[:ready], GeneratedPost.statuses[:posted] ])
      .where.not(id: post.id)
      .order(created_at: :desc)
      .limit(RECENT_POST_LIMIT)
      .map do |recent_post|
        {
          "id" => recent_post.id,
          "title" => recent_post.title.to_s,
          "caption" => truncate_text(recent_post.post_body, 700),
          "hashtags" => Array(recent_post.hashtags),
          "created_at" => recent_post.created_at.iso8601
        }
      end
  end

  def truncate_text(text, max_chars)
    str = text.to_s
    str.length > max_chars ? "#{str[0, max_chars]}..." : str
  end
end
