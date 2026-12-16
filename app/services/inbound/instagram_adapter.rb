# Parses Instagram DM webhook payloads into conversations + messages.
# Called by ProcessWebhookJob when platform is "instagram".
#
# Detects owner direct replies via two signals:
# 1. is_echo events (IG sends these reliably)
# 2. delivery receipts for message IDs we didn't send (fallback)
# In both cases, pending Dashi drafts for that conversation are expired.
module Inbound
  class InstagramAdapter < BaseMessagingAdapter
    def process(business, webhook_payload)
      messages = []

      webhook_payload["entry"]&.each do |entry|
        entry["messaging"]&.each do |event|
          sender_id = event.dig("sender", "id")
          recipient_id = event.dig("recipient", "id")

          # Echo: owner replied directly
          if event.dig("message", "is_echo")
            handle_echo(business, recipient_id) if recipient_id
            next
          end

          # Delivery receipt: check if owner sent it directly
          if event["delivery"]
            handle_delivery(business, event["delivery"], sender_id)
            next
          end

          # Read receipt — skip
          next if event["read"]

          next unless event["message"]

          text = event.dig("message", "text")
          message_id = event.dig("message", "mid")
          next if text.blank?

          conversation = find_or_create_conversation(business, sender_id)
          message = create_message(conversation, text, message_id)
          messages << message if message
        end
      end

      messages
    end

    private

    def platform
      "instagram"
    end

    # Same logic as FacebookAdapter — if delivered mids aren't ours, owner replied directly.
    def handle_delivery(business, delivery, customer_id)
      mids = Array(delivery["mids"])
      return if mids.empty?

      ours = Message.where(platform_message_id: mids).exists?
      return if ours

      Rails.logger.info("[InstagramAdapter] Owner direct reply detected via delivery receipt — expiring pending drafts for customer #{customer_id}")
      handle_echo(business, customer_id)
    end

    # Instagram DMs use the parent Facebook Page token for API access.
    # The PlatformConnection#access_token method delegates to parent automatically.
    def fetch_customer_name(business, sender_id)
      ig_conn = business.instagram_connection
      return anonymous_name(sender_id) unless ig_conn

      graph = Koala::Facebook::API.new(ig_conn.access_token)
      profile = graph.get_object(sender_id, fields: "name,username")
      profile["name"].presence || profile["username"].presence || anonymous_name(sender_id)
    rescue Koala::Facebook::ClientError
      anonymous_name(sender_id)
    end

  end
end
