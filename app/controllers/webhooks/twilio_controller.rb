# Receives the business owner's SMS/WhatsApp replies via Twilio webhook.
# This is the owner-facing side of the pipeline (not customer-facing).
# Owner actions: "1" = approve draft, "2" = reject, anything else = revision request.
# After approve/reject, triggers notify_next_pending to send the next queued draft.
module Webhooks
  class TwilioController < ApplicationController
    include MessageActions

    skip_before_action :verify_authenticity_token

    # POST /webhooks/twilio — owner replies to SMS/WhatsApp
    def create
      unless valid_twilio_request?
        head :unauthorized
        return
      end

      from_raw = params["From"]
      is_whatsapp = from_raw&.start_with?("whatsapp:")
      from = from_raw&.sub(/\Awhatsapp:/, "")
      body = params["Body"]&.strip

      # Look up by either SMS or WhatsApp number — owner may reply from either.
      business = Business.find_by(sms_number: from) || Business.find_by(whatsapp_number: from)
      unless business
        head :ok
        return
      end

      # Any WhatsApp reply opens/refreshes the session window (20h conservative buffer).
      # While the window is open we can send free-form messages instead of templates.
      business.update!(whatsapp_session_expires_at: 20.hours.from_now) if is_whatsapp

      # Match the message the owner was actually notified about.
      # Includes failed messages (retry/dismiss flow).
      message = Message.joins(conversation: :business)
        .where(businesses: { id: business.id })
        .where(status: [:pending_approval, :send_failed])
        .where.not(notified_at: nil)
        .order(notified_at: :desc)
        .first

      # No active draft notification — route to Dashi agent
      unless message
        channel = business.notification_channel == "whatsapp" ? "whatsapp" : "sms"
        reply_text = handle_dashi_agent(business, body, channel: channel)
        if reply_text.present?
          render xml: "<Response><Message>#{ERB::Util.html_escape(reply_text)}</Message></Response>", content_type: "application/xml"
        else
          render xml: "<Response></Response>", content_type: "application/xml"
        end
        return
      end

      result = resolve_owner_reply(body, message)

      if result == :reject
        locale = business.owner_locale
        reply = I18n.t("sms.rejected", locale: locale)
        render xml: "<Response><Message>#{reply}</Message></Response>", content_type: "application/xml"
      else
        render xml: "<Response></Response>", content_type: "application/xml"
      end
    end

    private

    def valid_twilio_request?
      auth_token = ENV.fetch("TWILIO_AUTH_TOKEN") { Rails.application.credentials.dig(:twilio_auth_token) }
      validator = Twilio::Security::RequestValidator.new(auth_token)
      validator.validate(
        request.original_url,
        request.POST,
        request.headers["X-Twilio-Signature"] || ""
      )
    end
  end
end
