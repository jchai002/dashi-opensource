# Shared logic for inbound messaging adapters (Facebook, Instagram).
# Subclasses implement #platform and #fetch_customer_name; everything else
# (conversation upsert, message creation, anonymous naming) lives here.
#
# Echo handling: when Meta sends back an is_echo event (owner replied directly
# on the platform), we expire any pending Dashi drafts for that conversation
# and unblock the notification queue. This prevents stale drafts from sitting
# in the queue for hours after the owner already handled the conversation.
module Inbound
  class BaseMessagingAdapter
    include CustomerNaming

    private

    # Subclasses must return the platform string (e.g. "facebook", "instagram").
    def platform
      raise NotImplementedError, "#{self.class} must implement #platform"
    end

    def find_or_create_conversation(business, sender_id)
      business.conversations.find_or_create_by!(
        platform: platform,
        platform_conversation_id: sender_id
      ) do |conv|
        conv.customer_platform_id = sender_id
        conv.customer_name = fetch_customer_name(business, sender_id)
      end
    end

    def create_message(conversation, text, message_id)
      conversation.messages.find_or_create_by!(platform_message_id: message_id) do |msg|
        msg.direction = :inbound
        msg.content = text
        msg.status = :unprocessed
      end
    end


    # Owner replied directly on the platform (not via Dashi's SMS/WhatsApp flow).
    # Expire any pending drafts for this conversation so they don't block the queue.
    def handle_echo(business, sender_id)
      conversation = business.conversations.find_by(
        platform: platform,
        platform_conversation_id: sender_id
      )
      return unless conversation

      pending = conversation.messages.where(
        status: [:unprocessed, :pending_draft, :pending_approval]
      )
      return unless pending.exists?

      Rails.logger.info("[#{self.class}] Owner replied directly — expiring #{pending.count} pending messages for conversation #{conversation.id}")
      pending.update_all(status: Message.statuses[:expired])

      # Unblock the notification queue for this business
      next_msg = Message.next_pending_for(business).first
      SendNotificationJob.perform_later(next_msg.id) if next_msg
    end

  end
end
