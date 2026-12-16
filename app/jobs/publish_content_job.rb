# Publishes a ContentAdaptation to its target platform via the Graph API.
# Called when the owner clicks "Post via API" instead of using the extension.
# Guards against double-publish with the `publishing` flag.
class PublishContentJob < ApplicationJob
  queue_as :default

  def perform(adaptation_id)
    adaptation = ContentAdaptation.find(adaptation_id)
    return unless adaptation.ready?
    return if adaptation.publishing? || adaptation.posted?

    adaptation.update!(publishing: true, publish_error: nil)

    adapter = case adaptation.target_platform
              when "facebook" then Outbound::FacebookPublishAdapter.new
              when "instagram" then Outbound::InstagramPublishAdapter.new
              else raise ArgumentError, "Unsupported platform: #{adaptation.target_platform}"
              end

    result = adapter.publish(adaptation)

    adaptation.update!(
      status: :posted,
      posted_at: Time.current,
      platform_post_id: result[:post_id],
      post_url: result[:post_url],
      publish_method: "api",
      publishing: false
    )
  rescue => e
    adaptation&.update!(
      publish_error: e.message,
      publishing: false
    )
    Rails.logger.error "[PublishContentJob] Failed for adaptation #{adaptation_id}: #{e.message}"
    raise
  end
end
