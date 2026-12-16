# Sends AI drafts to the business owner via Twilio's WhatsApp API.
# Drop-in alternative to WhatsappAdapter (Meta Cloud API). Swap between them
# by setting WHATSAPP_PROVIDER=twilio (defaults to "meta").
#
# Twilio WhatsApp works like Twilio SMS but with a "whatsapp:" prefix on
# the from/to numbers. No session window or template logic needed — Twilio
# handles the 24-hour window internally and falls back to templates
# configured in the Twilio console.
module Outbound
  class TwilioWhatsappAdapter < BaseAdapter
    def initialize(client: nil)
      @client = client || Twilio::REST::Client.new(
        ENV.fetch("TWILIO_ACCOUNT_SID") { Rails.application.credentials.dig(:twilio_account_sid) },
        ENV.fetch("TWILIO_AUTH_TOKEN") { Rails.application.credentials.dig(:twilio_auth_token) }
      )
    end

    def send_draft(message, pending_counts: { messages: 0, reviews: 0 })
      business = message.business
      conversation = message.conversation

      if business.whatsapp_session_active?
        begin
          send_freeform(business, message, conversation, pending_counts)
        rescue Twilio::REST::RestError => e
          Rails.logger.warn "[TwilioWhatsApp] Freeform failed (#{e.message}), falling back to template"
          business.update!(whatsapp_session_expires_at: nil)
          send_template(business, message, conversation)
        end
      else
        send_template(business, message, conversation)
      end
    end

    def send_raw(business, body)
      send_text(to: business.notification_number, body: body)
    end

    # Plain text message — same interface as WhatsappAdapter.
    def send_text(to:, body:)
      @client.messages.create(
        from: whatsapp_from,
        to: whatsapp_number(to),
        body: body
      )
    end

    private

    # Session is open — send freeform text with full draft details.
    def send_freeform(business, message, conversation, pending_counts)
      Rails.logger.info "[TwilioWhatsApp] Sending freeform to #{business.notification_number}"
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
        from: whatsapp_from,
        to: whatsapp_number(business.notification_number),
        body: body
      )
    end

    # Session closed — must use pre-approved template.
    # Template variables: {{1}}=customer_name, {{2}}=platform,
    # {{3}}=customer_message, {{4}}=draft_reply
    def send_template(business, message, conversation)
      customer_text = truncate(recent_customer_messages(message).join("\n"), 400)

      vars = {
        "platform" => conversation.platform,
        "customer_name" => conversation.customer_name,
        "customer_message" => customer_text,
        "draft_reply" => truncate(message.ai_draft, 400)
      }.to_json

      Rails.logger.info "[TwilioWhatsApp] Sending template (#{template_sid}) to #{business.notification_number}"

      @client.messages.create(
        from: whatsapp_from,
        to: whatsapp_number(business.notification_number),
        content_sid: template_sid,
        content_variables: vars
      )
    end

    def template_sid
      ENV.fetch("TWILIO_WHATSAPP_TEMPLATE_SID")
    end

    # Twilio WhatsApp requires the "whatsapp:" prefix on both from and to.
    def whatsapp_from
      "whatsapp:#{twilio_whatsapp_number}"
    end

    def whatsapp_number(number)
      num = number.to_s.sub(/\Awhatsapp:/, "").strip
      "whatsapp:#{num}"
    end

    def twilio_whatsapp_number
      ENV.fetch("TWILIO_WHATSAPP_NUMBER") { Rails.application.credentials.dig(:twilio_whatsapp_number) }
    end
  end
end
