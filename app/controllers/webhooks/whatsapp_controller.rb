# Receives the business owner's WhatsApp replies via Meta Cloud API webhook.
# This replaces TwilioController for WhatsApp — same logic, different transport.
# Owner actions: "1" = approve draft, "2" = reject, anything else = revision request.
# After approve/reject, triggers notify_next_pending to send the next queued draft.
#
# Meta sends webhooks as JSON (not form-encoded like Twilio).
# Verification uses X-Hub-Signature-256 (same as FB/IG webhooks).
module Webhooks
  class WhatsappController < ApplicationController
    include MessageActions
    include WebhookSignatureVerification

    skip_before_action :verify_authenticity_token

    # GET /webhooks/whatsapp — Meta verification challenge
    def verify
      mode = params["hub.mode"]
      token = params["hub.verify_token"]
      challenge = params["hub.challenge"]

      if mode == "subscribe" && token == verify_token
        render plain: challenge, status: :ok
      else
        head :forbidden
      end
    end

    # POST /webhooks/whatsapp — incoming messages from owner
    def create
      whatsapp_secret = ENV.fetch("META_APP_SECRET") { Rails.application.credentials.dig(:meta_app_secret) }
      unless valid_hub_signature?(whatsapp_secret)
        head :unauthorized
        return
      end

      payload = JSON.parse(request.raw_post)

      # Meta sends a variety of webhook types — we only care about messages.
      messages = extract_messages(payload)
      messages.each { |msg| handle_message(msg) }

      head :ok
    end

    private

    # Extracts message objects from Meta's nested webhook payload.
    # Structure: entry[] -> changes[] -> value.messages[]
    def extract_messages(payload)
      messages = []
      (payload["entry"] || []).each do |entry|
        (entry["changes"] || []).each do |change|
          value = change["value"] || {}
          next unless value["messaging_product"] == "whatsapp"

          (value["messages"] || []).each do |msg|
            # We handle text messages and button replies (interactive)
            from = msg["from"] # phone number without whatsapp: prefix
            text = extract_text(msg)
            next if text.blank?

            messages << { from: from, body: text }
          end
        end
      end
      messages
    end

    # Extracts the text content from either a text message or an interactive
    # button reply (used for template quick-reply buttons).
    def extract_text(msg)
      case msg["type"]
      when "text"
        msg.dig("text", "body")
      when "interactive"
        # Button reply payload — the button_reply.id is the payload ("1" or "2")
        msg.dig("interactive", "button_reply", "id") ||
          msg.dig("interactive", "button_reply", "title")
      end
    end

    def handle_message(msg)
      from = msg[:from]
      body = msg[:body]&.strip

      # Normalize — Meta sends numbers without + prefix
      normalized = from.start_with?("+") ? from : "+#{from}"

      business = Business.find_by(whatsapp_number: normalized) ||
                 Business.find_by(sms_number: normalized)
      return unless business

      # Any WhatsApp reply opens/refreshes the session window (20h conservative buffer).
      business.update!(whatsapp_session_expires_at: 20.hours.from_now)

      # Match the message the owner was actually notified about.
      # Includes failed messages (retry/dismiss flow).
      message = Message.for_business(business)
        .where(status: [:pending_approval, :send_failed])
        .where.not(notified_at: nil)
        .order(notified_at: :desc)
        .first

      # No active draft notification — route to Dashi agent
      unless message
        reply_text = handle_dashi_agent(business, body, channel: "whatsapp")
        Outbound::BaseAdapter.whatsapp_adapter.send_raw(business, reply_text) if reply_text.present?
        return
      end

      resolve_owner_reply(body, message)
    end

    def verify_token
      ENV.fetch("WHATSAPP_VERIFY_TOKEN") { Rails.application.credentials.dig(:whatsapp_verify_token) }
    end
  end
end
