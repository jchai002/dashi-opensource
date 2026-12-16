# Receives the business owner's Telegram replies via Telegram Bot API webhook.
# This is the owner-facing side of the pipeline (not customer-facing).
# Handles three types of updates:
#   1. /start <token> — linking flow (owner clicks deep link to connect Telegram)
#   2. Callback queries — inline button presses (Approve / Skip / KB Yes / KB No)
#   3. Text messages — revision feedback
# After approve/reject, triggers notify_next_pending to send the next queued draft.
module Webhooks
  class TelegramController < ApplicationController
    include MessageActions

    skip_before_action :verify_authenticity_token

    # POST /webhooks/telegram
    def create
      unless valid_webhook_secret?
        head :unauthorized
        return
      end

      update = JSON.parse(request.body.read)

      if update["callback_query"]
        handle_callback_query(update["callback_query"])
      elsif update.dig("message", "text")&.start_with?("/start")
        handle_start_command(update["message"])
      elsif update.dig("message", "text")
        handle_text_reply(update["message"])
      end

      head :ok
    end

    private

    # -- /start linking flow -------------------------------------------------
    # Owner clicked the deep link (https://t.me/BotName?start=TOKEN).
    # Match the token to a business, store the chat_id, send confirmation.
    def handle_start_command(msg)
      token = msg["text"].sub("/start ", "").strip
      return if token.blank? || token == "/start"

      business = Business.find_by(telegram_link_token: token)
      return unless business

      chat_id = msg["chat"]["id"]

      # If another business was previously linked to this Telegram account,
      # unlink it first — one Telegram account can only drive one business.
      # Match on both chat_id and notification_address since either could
      # be stale from a partial unlink.
      Business.where(telegram_chat_id: chat_id).or(
        Business.where(notification_address: "telegram:#{chat_id}")
      ).where.not(id: business.id)
        .update_all(telegram_chat_id: nil, telegram_linked_at: nil,
                    notification_address: nil)

      business.update!(
        telegram_chat_id: chat_id,
        telegram_link_token: nil,
        telegram_linked_at: Time.current,
        notification_address: "telegram:#{chat_id}"
      )

      # Broadcast updates to all pages subscribed to [business, :settings]
      I18n.with_locale(business.owner_locale) do
        # Settings page: telegram status frame
        Turbo::StreamsChannel.broadcast_replace_to(
          [business, :settings],
          target: "telegram_status",
          partial: "businesses/telegram_status",
          locals: { business: business }
        )

        # Settings page: notifications card (warning banner + channel state)
        Turbo::StreamsChannel.broadcast_replace_to(
          [business, :settings],
          target: "notifications_card",
          partial: "businesses/notifications_card",
          locals: { business: business }
        )

        # Sitewide: notification banner
        Turbo::StreamsChannel.broadcast_replace_to(
          [business, :settings],
          target: "notification_banner",
          partial: "shared/notification_banner_content",
          locals: { business: business }
        )

        # Onboarding page: telegram section
        Turbo::StreamsChannel.broadcast_replace_to(
          [business, :settings],
          target: "onboarding_telegram_section",
          partial: "onboarding/telegram_section",
          locals: { business: business }
        )
      end

      locale = business.owner_locale
      send_telegram_message(
        chat_id: chat_id,
        text: I18n.t("telegram.linked_success", business_name: business.name, locale: locale)
      )
    end

    # -- Inline button presses (Approve / Skip / KB Yes / KB No) -------------
    def handle_callback_query(query)
      action, record_id = query["data"].to_s.split(":")

      case action
      when "kb_accept", "kb_reject"
        handle_kb_callback(query, action, record_id)
      when "approve", "reject"
        handle_message_callback(query, action, record_id)
      when "retry", "dismiss"
        handle_failed_callback(query, action, record_id)
      else
        answer_callback(query["id"])
      end
    end

    def handle_message_callback(query, action, message_id)
      message = Message.find_by(id: message_id)

      unless message&.pending_approval?
        locale = message&.business&.owner_locale
        answer_callback(query["id"], text: I18n.t("telegram.notification_expired", locale: locale))
        return
      end

      business = message.business
      unless business.telegram_chat_id == query["from"]["id"]
        answer_callback(query["id"])
        return
      end

      locale = business.owner_locale

      result = action == "approve" ? approve_message(message) : reject_message(message)
      feedback = result == :approve ? I18n.t("telegram.approved", locale: locale) : I18n.t("telegram.rejected", locale: locale)
      answer_callback(query["id"], text: feedback)
    end

    # Handles Retry/Dismiss button presses for failed send notifications.
    def handle_failed_callback(query, action, message_id)
      message = Message.find_by(id: message_id)

      unless message&.send_failed?
        locale = message&.business&.owner_locale
        answer_callback(query["id"], text: I18n.t("telegram.notification_expired", locale: locale))
        return
      end

      business = message.business
      unless business.telegram_chat_id == query["from"]["id"]
        answer_callback(query["id"])
        return
      end

      locale = business.owner_locale

      if action == "retry"
        result = retry_send(message)
        key = result == :delivery_unknown ? "flash.delivery_unknown" : "telegram.retrying"
        answer_callback(query["id"], text: I18n.t(key, locale: locale))
      else
        dismiss_failed(message)
        answer_callback(query["id"], text: I18n.t("telegram.dismissed", locale: locale))
      end
    end

    # Handles Yes/No button presses for KB update suggestions.
    def handle_kb_callback(query, action, suggestion_id)
      suggestion = KbSuggestion.find_by(id: suggestion_id)

      unless suggestion&.pending?
        locale = suggestion&.business&.owner_locale
        answer_callback(query["id"], text: I18n.t("telegram.suggestion_expired", locale: locale))
        return
      end

      business = suggestion.business
      unless business.telegram_chat_id == query["from"]["id"]
        answer_callback(query["id"])
        return
      end

      locale = business.owner_locale

      if action == "kb_accept"
        suggestion.update!(status: :accepted)
        ApplyKbSuggestionJob.perform_later(suggestion.id)
        answer_callback(query["id"], text: I18n.t("telegram.kb_accepted", locale: locale))
      else
        suggestion.update!(status: :rejected)
        answer_callback(query["id"], text: I18n.t("telegram.kb_rejected", locale: locale))
      end
    end

    # -- Text replies (revision feedback or KB suggestion) --------------------
    def handle_text_reply(msg)
      chat_id = msg["chat"]["id"]
      business = Business.find_by(telegram_chat_id: chat_id)
      return unless business

      body = msg["text"].strip
      active_message = find_active_message(business)

      # No active draft — route to Dashi agent for booking, KB, TN, questions
      unless active_message
        reply_text = handle_dashi_agent(business, body, channel: "telegram")
        send_telegram_message(chat_id: chat_id, text: reply_text) if reply_text.present?
        return
      end

      result = resolve_owner_reply(body, active_message)
      locale = business.owner_locale

      feedback = case result
                 when :approve then I18n.t("telegram.approved", locale: locale)
                 when :reject  then I18n.t("telegram.rejected", locale: locale)
                 when :delivery_unknown then I18n.t("flash.delivery_unknown", locale: locale)
                 else               I18n.t("telegram.revision_received", locale: locale)
                 end
      send_telegram_message(chat_id: chat_id, text: feedback)
    end

    def find_active_message(business)
      Message.joins(conversation: :business)
        .where(businesses: { id: business.id })
        .where(status: [:pending_approval, :send_failed])
        .where.not(notified_at: nil)
        .order(notified_at: :desc)
        .first
    end

    # -- Telegram API helpers ------------------------------------------------

    def send_telegram_message(chat_id:, text:)
      token = ENV.fetch("TELEGRAM_BOT_TOKEN") { Rails.application.credentials.dig(:telegram_bot_token) }
      uri = URI("https://api.telegram.org/bot#{token}/sendMessage")
      Net::HTTP.post_form(uri, chat_id: chat_id, text: text)
    rescue => e
      Rails.logger.error "[Telegram] Failed to send message: #{e.message}"
    end

    # Telegram requires answering callback queries to dismiss the loading spinner.
    def answer_callback(callback_query_id, text: nil)
      token = ENV.fetch("TELEGRAM_BOT_TOKEN") { Rails.application.credentials.dig(:telegram_bot_token) }
      uri = URI("https://api.telegram.org/bot#{token}/answerCallbackQuery")
      params = { callback_query_id: callback_query_id }
      params[:text] = text if text
      Net::HTTP.post_form(uri, params)
    rescue => e
      Rails.logger.error "[Telegram] Failed to answer callback: #{e.message}"
    end

    # Telegram sends a secret token in the X-Telegram-Bot-Api-Secret-Token header
    # (configured when setting the webhook via setWebhook API).
    def valid_webhook_secret?
      expected = ENV["TELEGRAM_WEBHOOK_SECRET"]

      # In production, reject all requests if the secret isn't configured.
      # In dev/test, skip validation so local testing works without Telegram setup.
      if expected.blank?
        return !Rails.env.production?
      end

      ActiveSupport::SecurityUtils.secure_compare(expected, request.headers["X-Telegram-Bot-Api-Secret-Token"].to_s)
    end
  end
end
