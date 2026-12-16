# Posts the approved reply to a Google review via the Business Profile API.
# Called by DeliverOutboundReplyJob with the saved approved text.
# Constructs the full review resource name from the Google PlatformConnection's
# credentials (account_id, location_id) plus the review ID.
module Outbound
  class GoogleReplyAdapter
    def deliver_reply(message, text:)
      conversation = message.conversation
      business = conversation.business
      google_conn = business.google_connection

      # platform_conversation_id holds the review ID
      account_id = google_conn.credentials["account_id"]
      location_id = google_conn.platform_asset_id
      review_name = "#{account_id}/#{location_id}/reviews/#{conversation.platform_conversation_id}"

      api = GoogleBusinessApi.new(google_conn)
      api.reply_to_review(review_name, text)
      # Google updates one reply resource rather than returning a new message ID.
      "#{review_name}/reply"
    rescue GoogleBusinessApi::Error => error
      raise unless (400..499).cover?(error.status) && error.status != 408

      raise DeliveryRejected.new("Google delivery rejected (#{error.status})", retryable: error.status == 429)
    end
  end
end
