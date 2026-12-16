# Sends the KB update suggestion to the business owner via SMS/WhatsApp/Telegram.
# Only sends if: (1) there's a pending suggestion, (2) no draft notification
# is currently active (so the owner isn't confused about what to reply to).
# Waits up to 5 minutes for the notification queue to clear before giving up.
class KbSuggestionNotifyJob < ApplicationJob
  include Outbound::TwilioClient

  queue_as :default

  def perform(business_id)
    business = Business.find(business_id)

    # Expire stale suggestions the owner never responded to
    business.kb_suggestions.actionable
      .where("created_at < ?", Message::NOTIFICATION_EXPIRY.ago)
      .update_all(status: KbSuggestion.statuses[:expired])

    suggestion = business.kb_suggestions.actionable.order(:created_at).first
    return unless suggestion

    # Don't send while the owner has an active draft notification — wait
    if owner_has_active_notification?(business)
      # Re-enqueue with delay, but only once
      return if executions > 1
      self.class.set(wait: 5.minutes).perform_later(business_id)
      return
    end

    locale = business.owner_locale
    send_via_channel(business, suggestion, locale)

    Rails.logger.info "[KbSuggestionNotifyJob] Sent KB suggestion to business #{business.id}"
  rescue StandardError => e
    # Error strategy: swallow — KB suggestions are non-critical and retrying
    # could send duplicate messages to the owner.
    Rails.logger.warn "[KbSuggestionNotifyJob] Failed for business #{business.id}: #{e.message}"
  end

  private

  def send_via_channel(business, suggestion, locale)
    sms_key = suggestion.temporary? ? "sms.kb_temp_suggestion" : "sms.kb_suggestion"
    tg_key = suggestion.temporary? ? "telegram.kb_temp_suggestion" : "telegram.kb_suggestion"

    case business.notification_channel
    when "telegram"
      return if ENV["TELEGRAM_BOT_TOKEN"].blank?
      body = I18n.t(tg_key, suggestion: suggestion.suggested_update, locale: locale)
      Outbound::TelegramAdapter.new.send_kb_suggestion(
        chat_id: business.telegram_chat_id,
        text: body,
        suggestion_id: suggestion.id,
        locale: locale
      )
    when "whatsapp"
      whatsapp_configured = ENV["WHATSAPP_PROVIDER"] == "twilio" ? ENV["TWILIO_ACCOUNT_SID"].present? : ENV["WHATSAPP_PHONE_NUMBER_ID"].present?
      return unless whatsapp_configured
      body = I18n.t(sms_key, suggestion: suggestion.suggested_update, locale: locale)
      Outbound::BaseAdapter.whatsapp_adapter.send_text(to: business.notification_number, body: body)
    when "sms"
      return if ENV["TWILIO_ACCOUNT_SID"].blank?
      body = I18n.t(sms_key, suggestion: suggestion.suggested_update, locale: locale)
      twilio_client.messages.create(from: twilio_phone_number, to: business.notification_number, body: body)
    end
  end

  def owner_has_active_notification?(business)
    Message.owner_has_active_notification?(business)
  end

end
