# Notifies the business owner that a reply failed to send. Info only — no
# input needed, no queue blocking. Sent AFTER all pending drafts are cleared
# so it doesn't interrupt the approval flow.
#
# Does NOT set notified_at or block the queue — owner can ignore this.
class NotifySendFailureJob < ApplicationJob
  queue_as :default

  def perform(message_id)
    message = Message.find(message_id)
    return unless message.send_failed?

    business = message.business

    # Only send failure notifications after the draft queue is clear.
    # If there are still pending drafts, re-enqueue to try later.
    if Message.next_pending_for(business).exists?
      self.class.set(wait: 1.minute).perform_later(message_id)
      return
    end

    conversation = message.conversation
    locale = business.owner_locale

    delivery = message.outbound_delivery
    booking = delivery&.booking_ids&.any?
    key = if delivery&.unknown?
            booking ? "booking_delivery_unknown" : "reply_delivery_unknown"
          elsif delivery&.failed?
            booking ? "booking_delivery_failed" : "reply_delivery_failed"
          elsif message.booking_params.present? && delivery.nil?
            "booking_commit_failed"
          else
            "send_failed"
          end
    body = I18n.t("notifications.#{key}",
      customer_name: conversation.customer_name,
      platform: conversation.platform,
      locale: locale)

    adapter = case business.notification_channel
              when "sms" then Outbound::SmsAdapter.new
              when "whatsapp" then Outbound::BaseAdapter.whatsapp_adapter
              when "telegram" then Outbound::TelegramAdapter.new
              end

    adapter&.send_raw(business, body)
  rescue StandardError => e
    # Don't retry failure notifications — just log. Avoid notification loops.
    Rails.logger.error "[NotifySendFailureJob] Could not notify owner: #{e.message}"
  end
end
