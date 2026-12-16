# Sends a FYI notification to the business owner after Dashi auto-replies
# to a customer message. Unlike SendNotificationJob, this doesn't wait for
# approval — the reply is already sent. It's informational only so the owner
# knows what was said on their behalf.
class NotifyAutoReplyJob < ApplicationJob
  queue_as :default

  def perform(message_id, delivery_id: nil)
    message = Message.find(message_id)
    delivery = message.outbound_deliveries.find(delivery_id) if delivery_id
    return unless delivery ? delivery.sent? : message.sent?

    business = message.business
    return unless business.notifications_deliverable?
    conversation = message.conversation
    locale = business.owner_locale

    text = I18n.t("notifications.auto_replied",
      customer_name: conversation.customer_name,
      platform: conversation.platform.titleize,
      customer_message: message.content.to_s.truncate(300),
      reply: (delivery ? delivery.body : message.ai_draft).to_s.truncate(400),
      locale: locale)

    adapter = case business.notification_channel
              when "sms" then Outbound::SmsAdapter.new
              when "whatsapp" then Outbound::BaseAdapter.whatsapp_adapter
              when "telegram" then Outbound::TelegramAdapter.new
              else return
              end

    adapter.send_raw(business, text)
  rescue => e
    # FYI notification — don't retry or fail the pipeline if it doesn't go through
    Rails.logger.warn "[NotifyAutoReplyJob] Failed for message #{message_id}: #{e.message}"
  end
end
