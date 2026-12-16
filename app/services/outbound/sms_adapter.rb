# Sends the AI draft to the business owner via Twilio SMS for approval.
# Called by SendNotificationJob when the business's notification_channel is "sms".
# Formats a localized notification with the customer's message(s) and the AI draft,
# plus instructions to reply "1" (approve), "2" (reject), or type a revision.
module Outbound
  class SmsAdapter < BaseAdapter
    def initialize(client: nil)
      @client = client || Twilio::REST::Client.new(
        ENV.fetch("TWILIO_ACCOUNT_SID") { Rails.application.credentials.dig(:twilio_account_sid) },
        ENV.fetch("TWILIO_AUTH_TOKEN") { Rails.application.credentials.dig(:twilio_auth_token) }
      )
    end

    def send_raw(business, body)
      guard_us_only!(business.notification_number)
      @client.messages.create(
        from: phone_number,
        to: business.notification_number,
        body: body
      )
    end

    def send_draft(message, pending_counts: { messages: 0, reviews: 0 })
      business = message.business
      guard_us_only!(business.notification_number)
      conversation = message.conversation
      locale = business.owner_locale

      body = format_draft(
        locale: locale,
        customer_name: conversation.customer_name,
        platform: conversation.platform,
        customer_messages: recent_customer_messages(message),
        ai_draft: message.ai_draft,
        pending_counts: pending_counts,
        is_comment: conversation.comment?
      )

      @client.messages.create(
        from: phone_number,
        to: business.notification_number,
        body: body
      )
    end

    private

    def guard_us_only!(number)
      return if number&.start_with?("+1")
      raise "SMS blocked: #{number} is not a US number. Use WhatsApp or Telegram for international."
    end

    def phone_number
      ENV.fetch("TWILIO_PHONE_NUMBER") { Rails.application.credentials.dig(:twilio_phone_number) }
    end
  end
end
