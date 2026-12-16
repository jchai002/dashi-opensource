# Shared formatting and helper methods for all notification adapters.
# Each adapter inherits from this and implements its own send_draft method.
# The i18n_prefix method controls which locale namespace is used for
# notification text (e.g. "sms" for SMS/WhatsApp, "telegram" for Telegram).
module Outbound
  class BaseAdapter
    # Returns the correct WhatsApp adapter based on WHATSAPP_PROVIDER env var.
    # Set to "twilio" to use Twilio's WhatsApp API, defaults to "meta" (Cloud API).
    def self.whatsapp_adapter
      if ENV["WHATSAPP_PROVIDER"] == "twilio"
        TwilioWhatsappAdapter.new
      else
        WhatsappAdapter.new
      end
    end

    # Sends a plain text message to the business owner. Used for system
    # notifications like send failures. Subclasses implement channel-specific logic.
    def send_raw(business, body)
      raise NotImplementedError, "#{self.class}#send_raw not implemented"
    end

    private

    def truncate(text, max)
      text.length > max ? "#{text[0...max]}..." : text
    end

    # Collects all inbound messages that were batched into this draft.
    def recent_customer_messages(message)
      message.batched_customer_contents + [message.content]
    end

    # Override in subclasses that use a different i18n namespace (e.g. Telegram).
    def i18n_prefix
      "notifications"
    end

    def format_draft(locale:, customer_name:, platform:, customer_messages:, ai_draft:, pending_counts: {}, is_comment: false)
      prefix = i18n_prefix
      customer_text = truncate(customer_messages.join("\n"), 400)

      header_key = is_comment ? "#{prefix}.new_comment" : "#{prefix}.new_message"
      header = I18n.t(header_key,
        customer_name: customer_name, platform: platform,
        customer_message: customer_text, locale: locale)
      draft_label = I18n.t("#{prefix}.draft_reply",
        draft_reply: truncate(ai_draft, 400), locale: locale)
      instructions = I18n.t("#{prefix}.instructions", locale: locale)

      body = "#{header}\n\n#{draft_label}\n\n#{instructions}"

      queue_note = format_queue_note(pending_counts, locale)
      body += "\n\n#{queue_note}" if queue_note

      body
    end

    def format_queue_note(counts, locale)
      msgs = counts.fetch(:messages, 0)
      revs = counts.fetch(:reviews, 0)
      cmts = counts.fetch(:comments, 0)
      return nil if msgs == 0 && revs == 0 && cmts == 0

      prefix = i18n_prefix
      parts = []
      parts << I18n.t("#{prefix}.pending_messages", count: msgs, locale: locale) if msgs > 0
      parts << I18n.t("#{prefix}.pending_reviews", count: revs, locale: locale) if revs > 0
      parts << I18n.t("#{prefix}.pending_comments", count: cmts, locale: locale) if cmts > 0
      I18n.t("#{prefix}.pending_waiting", items: parts.join(" + "), locale: locale)
    end
  end
end
