# Sends AI drafts to the business owner via Meta WhatsApp Cloud API.
#
# Session window logic (same as before):
# - If the owner replied via WhatsApp within 20h, send a free-form text message.
# - If the session is closed, send a pre-approved template message.
#
# Meta's Cloud API endpoint:
#   POST https://graph.facebook.com/v21.0/{phone_number_id}/messages
require "net/http"
require "json"

module Outbound
  class WhatsappAdapter < BaseAdapter
    API_VERSION = "v21.0"

    def initialize
      @phone_number_id = ENV.fetch("WHATSAPP_PHONE_NUMBER_ID") { Rails.application.credentials.dig(:whatsapp_phone_number_id) }
      @access_token = ENV.fetch("WHATSAPP_ACCESS_TOKEN") { Rails.application.credentials.dig(:whatsapp_access_token) }
    end

    def send_draft(message, pending_counts: { messages: 0, reviews: 0 })
      business = message.business
      conversation = message.conversation
      locale = business.owner_locale

      if business.whatsapp_session_active?
        Rails.logger.info "[WhatsApp] Sending freeform (session active until #{business.whatsapp_session_expires_at})"
        begin
          send_freeform(business, message, conversation, locale, pending_counts)
        rescue => e
          Rails.logger.warn "[WhatsApp] Freeform failed (#{e.message}), falling back to template"
          send_template(business, message, conversation)
        end
      else
        Rails.logger.info "[WhatsApp] Sending template (no active session)"
        send_template(business, message, conversation)
      end
    end

    def send_raw(business, body)
      send_text(to: business.notification_number, body: body)
    end

    # Send a plain text message (used by KbSuggestionNotifyJob, ApplyKbSuggestionJob).
    def send_text(to:, body:)
      payload = {
        messaging_product: "whatsapp",
        to: normalize_number(to),
        type: "text",
        text: { body: body }
      }
      post_message(payload)
    end

    private

    # Session is open — send regular text message with full draft details.
    def send_freeform(business, message, conversation, locale, pending_counts)
      body = format_draft(
        locale: locale,
        customer_name: conversation.customer_name,
        platform: conversation.platform,
        customer_messages: recent_customer_messages(message),
        ai_draft: message.ai_draft,
        pending_counts: pending_counts,
        is_comment: conversation.comment?
      )

      payload = {
        messaging_product: "whatsapp",
        to: normalize_number(business.notification_number),
        type: "text",
        text: { body: body }
      }
      post_message(payload)
    end

    # Session is closed — must use pre-approved template.
    # Template variables: {{platform}}, {{customer_name}}, {{customer_message}}, {{draft_reply}}
    def send_template(business, message, conversation)
      customer_text = recent_customer_messages(message).join("\n")

      payload = {
        messaging_product: "whatsapp",
        to: normalize_number(business.notification_number),
        type: "template",
        template: {
          name: template_name,
          language: { code: "en" },
          components: [
            {
              type: "body",
              parameters: [
                { type: "text", parameter_name: "platform", text: conversation.platform },
                { type: "text", parameter_name: "customer_name", text: conversation.customer_name },
                { type: "text", parameter_name: "customer_message", text: truncate(customer_text, 400) },
                { type: "text", parameter_name: "draft_reply", text: truncate(message.ai_draft, 400) }
              ]
            }
          ]
        }
      }
      post_message(payload)
    end

    def post_message(payload)
      uri = URI("https://graph.facebook.com/#{API_VERSION}/#{@phone_number_id}/messages")
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true

      request = Net::HTTP::Post.new(uri)
      request["Authorization"] = "Bearer #{@access_token}"
      request["Content-Type"] = "application/json"
      request.body = payload.to_json

      response = http.request(request)
      data = JSON.parse(response.body)

      unless response.code.start_with?("2")
        error = data.dig("error", "message") || "Unknown WhatsApp API error"
        raise "WhatsApp Cloud API error (#{response.code}): #{error}"
      end

      data
    end

    # Strip the whatsapp: prefix and any non-digit chars except leading +
    def normalize_number(number)
      number.to_s.sub(/\Awhatsapp:/, "").strip
    end

    def template_name
      ENV.fetch("WHATSAPP_TEMPLATE_NAME") { "draft_notification" }
    end
  end
end
