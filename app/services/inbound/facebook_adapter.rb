# Parses Facebook Messenger webhook payloads into conversations + messages.
# Called by ProcessWebhookJob when platform is "facebook".
# Uses find_or_create_by! for idempotency — Meta can send duplicate webhooks.
#
# Detects owner direct replies via two signals:
# 1. is_echo events (if message_echoes subscription is active)
# 2. delivery receipts for message IDs we didn't send (more reliable,
#    works without special permissions)
# In both cases, pending Dashi drafts for that conversation are expired.
module Inbound
  class FacebookAdapter < BaseMessagingAdapter
    def process(business, webhook_payload)
      messages = []

      webhook_payload["entry"]&.each do |entry|
        entry["messaging"]&.each do |event|
          sender_id = event.dig("sender", "id")
          recipient_id = event.dig("recipient", "id")

          # Echo: owner replied directly (requires message_echoes subscription)
          if event.dig("message", "is_echo")
            handle_echo(business, recipient_id) if recipient_id
            next
          end

          # Delivery receipt: check if the delivered message was sent by us.
          # If not, the owner replied directly — expire pending drafts.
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
      "facebook"
    end

    # If a delivery receipt contains message IDs we didn't send, the owner
    # replied directly on the platform. Expire pending drafts for that customer.
    def handle_delivery(business, delivery, customer_id)
      mids = Array(delivery["mids"])
      return if mids.empty?

      # Check if ANY of the delivered mids are ours (sent by Dashi)
      ours = Message.where(platform_message_id: mids).exists?
      return if ours # We sent it — nothing to do

      # Owner sent these directly — expire pending drafts for this conversation
      Rails.logger.info("[FacebookAdapter] Owner direct reply detected via delivery receipt — expiring pending drafts for customer #{customer_id}")
      handle_echo(business, customer_id)
    end

    # Calls Facebook Graph API to get the sender's name for display purposes.
    # Falls back to "Customer" if the API call fails or no connection is configured.
    def fetch_customer_name(business, sender_id)
      fb_conn = business.facebook_connection
      return anonymous_name(sender_id) unless fb_conn

      graph = Koala::Facebook::API.new(fb_conn.access_token)
      profile = graph.get_object(sender_id, fields: "first_name,last_name")
      "#{profile['first_name']} #{profile['last_name']}".strip
    rescue Koala::Facebook::ClientError
      anonymous_name(sender_id)
    end
  end
end
