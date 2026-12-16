# Content Bridge pipeline step 2: Calls Adapter to translate and reformat
# parsed content for a target Western platform. Creates or updates a
# ContentAdaptation record with the adapted text, hashtags, and AI metrics.
#
# Mirrors ParseContentJob pattern: guard on status, call service, update record.
class AdaptContentJob < ApplicationJob
  queue_as :default

  def perform(item_id, target_platform)
    item = CrossPost.find(item_id)
    return unless item.parsed?

    adaptation = item.content_adaptations.find_or_initialize_by(target_platform: target_platform)
    adaptation.adapting!

    adapter = ContentBridge::Adapter.new
    result = adapter.adapt(item.parsed_content, target_platform: target_platform, business: item.business)
    AI::UsageLogger.log(business: item.business, caller: "content_bridge.adapt", response: result.ai_response)

    # Title stored separately for all platforms. UI handles display:
    # FB shows as dedicated reel title field, IG/TikTok merge into body.
    adaptation.update!(
      post_body: result.post_body,
      hashtags: result.hashtags,
      title: result.title.presence || adaptation.title,
      ai_provider: result.ai_response.model,
      ai_latency_ms: result.ai_response.latency_ms,
      ai_input_tokens: result.ai_response.input_tokens,
      ai_output_tokens: result.ai_response.output_tokens,
      ai_cost_cents: result.ai_response.cost_cents,
      status: :ready
    )
  rescue => e
    # Error strategy: re-raise — lets ActiveJob retry. Mark record as failed
    # so the UI reflects the error while retries are in progress.
    adaptation&.failed! if adaptation&.persisted? && !adaptation&.failed?
    raise
  end
end
