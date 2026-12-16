# Compares the original AI draft with the text the owner actually sent.
# Uses AI to determine if the edit reveals either:
#   1. A PERMANENT FACTUAL CORRECTION → merged into the main KB sections
#   2. A TEMPORARY NOTE (time-bound situation) → added to ## Temporary Notes
# Only creates a KbSuggestion if the AI identifies a clear correction or
# temporary situation — not tone/style tweaks.
#
# Triggered by the delivery job after a customer reply is successfully sent.
class AnalyzeEditJob < ApplicationJob
  queue_as :default

  def perform(message_id, delivery_id: nil)
    message = Message.find(message_id)
    business = message.conversation.business

    original = message.original_ai_draft
    final = delivery_id ? message.outbound_deliveries.find(delivery_id).body : message.ai_draft
    return if original.blank? || final.blank?
    return if original.strip == final.strip

    owner_raw = message.owner_raw_input
    result = classify_edit(original, final, owner_raw, business)
    return unless result

    KbSuggestion.create!(
      business: business,
      message: message,
      original_draft: original,
      final_text: final,
      suggested_update: result[:fact],
      suggestion_type: result[:type],
      status: :pending
    )

    # Notify the owner inline via SMS/WhatsApp (only if no draft is pending)
    KbSuggestionNotifyJob.perform_later(business.id)
  end

  private

  # Asks the AI to classify the edit. Returns the suggested KB update text
  # if it's a factual correction, or nil if it's just style/tone/situational.
  def classify_edit(original, final, owner_raw, business)
    provider = Brain.default_provider

    system = <<~SYSTEM
      You analyze edits a business owner made to an AI-drafted customer reply.
      Your job is to determine if the edit reveals either:
      1. A PERMANENT FACTUAL CORRECTION that should be saved to the knowledge base
      2. A TEMPORARY NOTE — a time-bound situation that the AI should know about

      PERMANENT FACTS — flag edits that correct:
      - Wrong hours, prices, addresses, phone numbers
      - Wrong service/product details (e.g. "we don't offer X" or "the price is Y not Z")
      - Wrong policies (e.g. "we do accept reservations" or "no walk-ins on weekends")
      - Missing key info the AI should know for future replies

      TEMPORARY NOTES — flag edits that reveal time-bound situations:
      - Out of stock items ("king crab out of stock until end of month")
      - Capacity limits ("fully booked today", "no reservations this weekend")
      - Temporary closures ("closed for renovation next week")
      - Limited-time offers or events ("20% off through Friday")
      - Any situation with an explicit or implied expiry

      DO NOT flag edits that are:
      - Tone or style changes (shorter, friendlier, more formal)
      - Greetings or sign-offs changes
      - Rewording that doesn't change the factual content
      - Minor phrasing preferences
      - Responses where the owner just wrote something completely different (not a correction)

      Be VERY conservative. When in doubt, output NONE. Most edits are style
      preferences, not factual corrections or temporary situations.
    SYSTEM

    prompt = <<~PROMPT
      Original AI draft:
      "#{original}"

      What the owner actually sent:
      "#{final}"
      #{"\nOwner's raw input (before AI polishing):\n\"#{owner_raw}\"" if owner_raw.present? && owner_raw.strip != final.strip}

      Current knowledge base (for context — don't repeat what's already there):
      #{business.knowledge_base.to_s.truncate(2000)}

      If this edit reveals a permanent fact OR a temporary situation, output your answer in this format:
      TYPE: permanent OR temporary
      FACT: the concise fact or note (one line only)

      For TEMPORARY notes, always convert relative dates to absolute dates using today's date (#{Date.current.strftime("%B %-d, %Y")}). For example:
      - "out of stock until end of month" → "FACT: King crab out of stock until March 31, 2026"
      - "fully booked today" → "FACT: Fully booked March 23, 2026"
      - "closed next week" → "FACT: Closed March 24–30, 2026"

      For PERMANENT facts, use ALL available signals together — the owner's raw input shows their actual intent, and the polished reply shows what was communicated to the customer. Combine both to extract the most complete and accurate fact. For example:
      - Raw input "we open weekdays 9-5" + polished reply "Yes, we are open on Thursdays from 9-5" → fact is "Hours: weekdays 9am-5pm" (raw input is broader, use that)
      - Raw input "yes" + polished reply "Yes, we do sell pillows!" → fact is "We sell pillows" (raw input confirms, polished reply has the detail)
      - Raw input "yes 20 bucks" + polished reply "Yes, haircuts are $20" → fact is "Haircuts: $20" (both contribute)

      If this is NOT a factual correction or temporary situation, output exactly: NONE
    PROMPT

    response = provider.draft(prompt: prompt, system: system)
    AI::UsageLogger.log(business: business, caller: "analyze_edit", response: response)

    text = response.text.strip
    return nil if text.blank? || text == "NONE"

    # Parse "TYPE: permanent/temporary\nFACT: ..." format
    type_match = text.match(/TYPE:\s*(permanent|temporary)/i)
    fact_match = text.match(/FACT:\s*(.+)/i)

    if type_match && fact_match
      { type: type_match[1].downcase, fact: fact_match[1].strip }
    else
      # Fallback: treat as permanent if AI didn't follow format
      { type: "permanent", fact: text }
    end
  rescue StandardError => e
    Rails.logger.warn "[AnalyzeEditJob] Error analyzing edit for business #{business.id}: #{e.message}"
    nil
  end
end
