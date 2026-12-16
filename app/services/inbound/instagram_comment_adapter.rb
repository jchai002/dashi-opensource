# Parses Instagram comment webhook payloads (entry[].changes[] where field="comments").
# Called by ProcessWebhookJob when platform is "instagram" and webhook_type is "comment".
# Filters out self-comments to avoid infinite reply loops.
module Inbound
  class InstagramCommentAdapter
    include CustomerNaming

    def process(business, webhook_payload)
      messages = []
      ig_conn = business.instagram_connection
      ig_user_id = ig_conn&.platform_asset_id

      webhook_payload["entry"]&.each do |entry|
        entry["changes"]&.each do |change|
          next unless change["field"] == "comments"

          value = change["value"] || {}
          comment_id = value["id"]
          text = value["text"]
          from_id = value.dig("from", "id")
          from_name = value.dig("from", "username") || anonymous_name(from_id)
          media_id = value.dig("media", "id")

          next if text.blank? || comment_id.blank?

          # Skip comments from the business's own IG account
          next if from_id.present? && from_id == ig_user_id

          conversation = business.conversations.find_or_create_by!(
            platform: "instagram",
            platform_conversation_id: comment_id
          ) do |conv|
            conv.conversation_type = :comment
            conv.customer_platform_id = from_id
            conv.customer_name = from_name
            conv.post_platform_id = media_id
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
