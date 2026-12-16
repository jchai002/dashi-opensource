# Classifies ambiguous owner replies to draft notifications.
#
# When the owner replies with something other than the explicit "1"/"2"
# (SMS/WhatsApp) or taps a button (Telegram), this service determines
# whether they actually meant to approve, reject, or provide revision
# feedback. Sits between the explicit-match check and the revision
# fallback in the webhook controllers.
#
# Uses a lightweight AI call to handle multilingual replies — owners
# may reply in Chinese, Arabic, etc. Falls back to :revise on any
# error so the existing edit loop always works as a safety net.
class OwnerIntentClassifier
  INTENT_APPROVE = :approve
  INTENT_REJECT  = :reject
  INTENT_REVISE  = :revise

  def initialize(provider: nil)
    @provider = provider || self.class.default_provider
  end

  def self.default_provider
    AI::ProviderFactory.fast_provider
  end

  # Classifies the owner's reply text into an intent.
  #
  # @param text [String] the owner's raw reply
  # @param message [Message] the message with the draft they're responding to
  # @return [Symbol] :approve, :reject, or :revise
  def classify(text, message)
    return INTENT_REVISE if text.blank?

    response = @provider.draft(
      prompt: build_prompt(text, message),
      system: system_prompt,
      max_tokens: 20
    )

    AI::UsageLogger.log(
      business: message.business,
      caller: "owner_intent_classifier",
      response: response
    )

    parse_intent(response.text)
  rescue => e
    Rails.logger.error "[OwnerIntentClassifier] Classification failed, defaulting to revise: #{e.message}"
    INTENT_REVISE
  end

  private

  def system_prompt
    <<~PROMPT
      You are classifying a business owner's reply to a draft notification.
      The owner was shown a draft reply to a customer message and asked to:
      - Send "1" to approve and send the draft
      - Send "2" to skip/reject the draft
      - Type feedback to revise the draft

      Your job: determine if the owner's reply means APPROVE, REJECT, or REVISE.

      Rules:
      - APPROVE: The owner wants to send the draft as-is. Examples: "yes", "send it", "looks good", "ok send", "go ahead", "perfect", "approve", "好", "发", "发送", "可以", "没问题", "ارسل", "موافق", "👍", "✅"
      - REJECT: The owner wants to skip this message entirely. Examples: "no", "skip", "don't send", "ignore", "不要", "跳过", "不发", "لا", "تخطي", "❌"
      - REVISE: The owner is giving feedback to change the draft. This is ANY text that contains specific instructions, corrections, or edits. Examples: "make it shorter", "add our hours", "太长了", "加上地址", "أضف الساعات"

      Respond with EXACTLY one word: APPROVE, REJECT, or REVISE.
    PROMPT
  end

  def build_prompt(text, message)
    draft_snippet = message.ai_draft.to_s.truncate(200)
    <<~PROMPT
      Draft shown to owner: "#{draft_snippet}"

      Owner's reply: "#{text}"

      Classification:
    PROMPT
  end

  def parse_intent(response_text)
    normalized = response_text.to_s.strip.upcase

    if normalized.include?("APPROVE")
      INTENT_APPROVE
    elsif normalized.include?("REJECT")
      INTENT_REJECT
    else
      INTENT_REVISE
    end
  end
end
