# Parses Facebook Page feed webhook payloads for comments on posts.
# Called by ProcessWebhookJob when platform is "facebook" and webhook_type is "comment".
# Does NOT inherit from BaseMessagingAdapter — feed webhooks have a completely
# different structure (entry[].changes[] vs entry[].messaging[]).
# Filters out self-comments to avoid infinite reply loops.
module Inbound
  class FacebookCommentAdapter
    include CustomerNaming

    def process(business, webhook_payload)
      messages = []
      page_id = business.monitored_facebook_connection&.platform_asset_id

      webhook_payload["entry"]&.each do |entry|
        entry["changes"]&.each do |change|
          next unless change["field"] == "feed"

          value = change["value"] || {}
          next unless value["item"] == "comment" && value["verb"] == "add"

          # Skip the business's own comments to avoid replying to ourselves
          from_id = value.dig("from", "id")
          next if from_id.present? && from_id == page_id

          comment_id = value["comment_id"]
          post_id = value["post_id"]
          text = value["message"]
          customer_name = value.dig("from", "name") || anonymous_name(from_id)

          next if text.blank? || comment_id.blank?

          conversation = business.conversations.find_or_create_by!(
            platform: "facebook",
            platform_conversation_id: comment_id
          ) do |conv|
            conv.conversation_type = :comment
            conv.customer_platform_id = from_id
            conv.customer_name = customer_name
            conv.post_platform_id = post_id
          end

          message = conversation.messages.find_or_create_by!(platform_message_id: comment_id) do |msg|
            msg.direction = :inbound
            msg.content = text
            msg.status = :unprocessed
            msg.parent_platform_id = comment_id
          end

          messages << message if message.previously_new_record?
        end
      end

      messages
    end

    private
  end
end
