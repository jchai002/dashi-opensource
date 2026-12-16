# Sends the AI draft to the business owner via Telegram Bot API for approval.
# Called by SendNotificationJob when the business's notification_channel is "telegram".
# Uses inline keyboard buttons (Approve / Skip) instead of text replies.
# The owner can also type a text message to request a revision, just like SMS/WhatsApp.
require "net/http"
require "json"

module Outbound
  class TelegramAdapter < BaseAdapter
    MAX_MESSAGE_LENGTH = 4096
    # Leave room for JSON overhead of inline keyboard markup
    TRUNCATE_LIMIT = 3800

    def initialize
      @token = ENV.fetch("TELEGRAM_BOT_TOKEN") { Rails.application.credentials.dig(:telegram_bot_token) }
    end

    def send_draft(message, pending_counts: { messages: 0, reviews: 0 })
      business = message.business
      chat_id = business.telegram_chat_id
      raise "Business #{business.id} has no Telegram chat_id" unless chat_id

      locale = business.owner_locale
      conversation = message.conversation

      body = format_draft(
        locale: locale,
        customer_name: conversation.customer_name,
        platform: conversation.platform,
        customer_messages: recent_customer_messages(message),
        ai_draft: message.ai_draft,
        pending_counts: pending_counts,
        is_comment: conversation.comment?
      )

      keyboard = {
        inline_keyboard: [[
          { text: I18n.t("telegram.btn_approve", locale: locale), callback_data: "approve:#{message.id}" },
          { text: I18n.t("telegram.btn_reject", locale: locale), callback_data: "reject:#{message.id}" }
        ]]
      }

      send_message(chat_id: chat_id, text: body, reply_markup: keyboard)
    end

    # Send a plain text message to the business owner with optional retry buttons.
    # Used by NotifySendFailureJob for interactive retry prompts.
    def send_raw(business, body, message: nil)
      chat_id = business.telegram_chat_id
      raise "Business #{business.id} has no Telegram chat_id" unless chat_id

      if message
        locale = business.owner_locale
        keyboard = {
          inline_keyboard: [[
            { text: I18n.t("telegram.btn_retry", locale: locale), callback_data: "retry:#{message.id}" },
            { text: I18n.t("telegram.btn_dismiss", locale: locale), callback_data: "dismiss:#{message.id}" }
          ]]
        }
        send_message(chat_id: chat_id, text: body, reply_markup: keyboard)
      else
        send_message(chat_id: chat_id, text: body)
      end
    end

    # Send a plain text message (used for linking confirmation and other notices).
    def send_text(chat_id:, text:)
      send_message(chat_id: chat_id, text: text)
    end

    # Send a KB suggestion with Yes/No inline keyboard buttons.
    # Used by KbSuggestionNotifyJob so the owner can accept/reject with one tap.
    def send_kb_suggestion(chat_id:, text:, suggestion_id:, locale: :en)
      keyboard = {
        inline_keyboard: [[
          { text: I18n.t("telegram.btn_kb_yes", locale: locale), callback_data: "kb_accept:#{suggestion_id}" },
          { text: I18n.t("telegram.btn_kb_no", locale: locale), callback_data: "kb_reject:#{suggestion_id}" }
        ]]
      }
      send_message(chat_id: chat_id, text: text, reply_markup: keyboard)
    end

    private

    def i18n_prefix
      "notifications"
    end

    # Overrides base to apply Telegram's stricter message length limit.
    def format_draft(locale:, customer_name:, platform:, customer_messages:, ai_draft:, pending_counts: {}, is_comment: false)
      customer_text = truncate(customer_messages.join("\n"), 400)

      header_key = is_comment ? "notifications.new_comment" : "notifications.new_message"
      header = I18n.t(header_key,
        customer_name: customer_name, platform: platform,
        customer_message: customer_text, locale: locale)
      draft_label = I18n.t("notifications.draft_reply",
        draft_reply: truncate(ai_draft, TRUNCATE_LIMIT - 500), locale: locale)
      instructions = I18n.t("telegram.instructions", locale: locale)

      body = "#{header}\n\n#{draft_label}\n\n#{instructions}"

      queue_note = format_queue_note(pending_counts, locale)
      body += "\n\n#{queue_note}" if queue_note

      truncate(body, TRUNCATE_LIMIT)
    end

    def send_message(chat_id:, text:, reply_markup: nil)
      uri = URI("https://api.telegram.org/bot#{@token}/sendMessage")
      payload = { chat_id: chat_id, text: text, parse_mode: "HTML" }
      payload[:reply_markup] = reply_markup.to_json if reply_markup

      response = Net::HTTP.post_form(uri, payload)
      data = JSON.parse(response.body)

      unless data["ok"]
        raise "Telegram API error: #{data["description"]} (code: #{data["error_code"]})"
      end

      data
    end
  end
end
