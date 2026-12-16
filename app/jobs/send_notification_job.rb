# Pipeline step 3: Sends the AI draft to the business owner via SMS, WhatsApp, or Telegram.
# Implements a sequential queue — only one active notification per business at a time.
# If the owner already has an unresolved notification, this message stays in the DB
# and gets picked up by notify_next_pending in the webhook controller after the owner acts.
# Also schedules ExpireMessageJob to auto-expire after 24 hours of no response.
class SendNotificationJob < ApplicationJob
  queue_as :default

  def perform(message_id)
    message = Message.find(message_id)
    return unless message.pending_approval?
    return if message.ai_draft.blank? # Batch-covered message — no draft to notify about

    # Can't deliver — notifications disabled or channel not configured.
    # Draft stays in dashboard, owner can approve from there.
    unless message.business.notifications_deliverable?
      Rails.logger.info "[SendNotificationJob] Notifications not deliverable for business #{message.business.id} — skipping push"
      return
    end

    # Don't flood the owner — only one active notification at a time.
    # If another message is already awaiting response, this one waits in the DB
    # and gets picked up after the owner acts on the current one.
    if owner_has_active_notification?(message)
      Rails.logger.info "[SendNotificationJob] Skipping — owner already has an active notification"
      return
    end

    unless channel_configured?(message.business)
      Rails.logger.info "[SendNotificationJob] Channel not configured — logging draft"
      Rails.logger.info "[SendNotificationJob] To: #{message.business.notification_number}"
      Rails.logger.info "[SendNotificationJob] Draft: #{message.ai_draft}"
    else
      adapter = case message.business.notification_channel
                when "sms" then Outbound::SmsAdapter.new
                when "whatsapp" then Outbound::BaseAdapter.whatsapp_adapter
                when "telegram" then Outbound::TelegramAdapter.new
                else raise ArgumentError, "Unknown channel: #{message.business.notification_channel}"
                end

      pending_counts = pending_queue_counts(message)

      begin
        adapter.send_draft(message, pending_counts: pending_counts)
      rescue => e
        Rails.logger.error "[SendNotificationJob] Delivery failed: #{e.message}"
        raise # Re-raise so ActiveJob retries — don't mark as notified
      end
    end

    message.update!(notified_at: Time.current)
    ExpireMessageJob.set(wait: Message::NOTIFICATION_EXPIRY).perform_later(message.id)

    # No need to reject KB suggestions here — TwilioController routes "1"
    # to the active draft first, KB suggestions only if no draft is pending.
  end

  private

  # True when the required credentials for the business's channel are present.
  def channel_configured?(business)
    case business.notification_channel
    when "telegram" then ENV["TELEGRAM_BOT_TOKEN"].present?
    when "whatsapp"
      ENV["WHATSAPP_PROVIDER"] == "twilio" ? ENV["TWILIO_ACCOUNT_SID"].present? : ENV["WHATSAPP_PHONE_NUMBER_ID"].present?
    when "sms" then ENV["TWILIO_ACCOUNT_SID"].present?
    else false
    end
  end

  # Checks if this business already has a message the owner was notified about
  # but hasn't acted on yet. Stale notifications (> 24h) are auto-expired so
  # they don't block the queue forever if ExpireMessageJob was lost (e.g. dev restart).
  def owner_has_active_notification?(message)
    # Expire stale notifications (> 24h) so they don't block the queue forever
    # if ExpireMessageJob was lost (e.g. dev server restart).
    Message.active_notifications_for(message.business)
      .where(status: :pending_approval)
      .where.not(id: message.id)
      .where(notified_at: ...Message::NOTIFICATION_EXPIRY.ago)
      .update_all(status: Message.statuses[:expired])

    Message.owner_has_active_notification?(message.business, exclude_message: message)
  end

  # Count how many other messages are waiting in the queue, split by type.
  # Returns { messages: N, reviews: N, comments: N } so the notification
  # can show a breakdown.
  def pending_queue_counts(message)
    pending = Message.for_business(message.business)
      .where(status: :pending_approval)
      .where(notified_at: nil)
      .where.not(id: message.id)
      .where.not(ai_draft: nil)

    reviews = pending.where(conversations: { platform: "google" }).count
    comments = pending.where(conversations: { conversation_type: :comment }).count
    messages = pending.count - reviews - comments
    { messages: messages, reviews: reviews, comments: comments }
  end
end
