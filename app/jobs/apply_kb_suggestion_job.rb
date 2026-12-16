# Merges an accepted KB suggestion into the business's knowledge base using AI.
# Instead of blindly appending (which creates contradictions), the AI rewrites
# the relevant section of the KB to incorporate the correction seamlessly.
# If the KB is empty, just sets the suggestion as the initial content.
class ApplyKbSuggestionJob < ApplicationJob
  include Outbound::TwilioClient

  queue_as :default

  # Only one KB edit per business at a time — each merge reads the current KB,
  # calls AI, and writes back. Concurrent edits would overwrite each other.
  limits_concurrency to: 1, key: ->(suggestion_id) {
    "apply_kb:#{KbSuggestion.find(suggestion_id).business_id}"
  }

  def perform(suggestion_id)
    suggestion = KbSuggestion.find(suggestion_id)
    return unless suggestion.accepted?

    business = suggestion.business
    kb = business.knowledge_base.to_s

    if suggestion.temporary?
      notes = business.temporary_notes.to_s
      updated = notes.blank? ? "- #{suggestion.suggested_update}" : "#{notes}\n- #{suggestion.suggested_update}"
      # Prune expired notes while adding the new one
      updated = prune_expired_notes(updated, business)
      business.update!(temporary_notes: updated)
      Rails.logger.info "[ApplyKbSuggestion] Added temporary note #{suggestion.id} for business #{business.id}"
    elsif kb.blank?
      business.update!(knowledge_base: suggestion.suggested_update)
      Rails.logger.info "[ApplyKbSuggestion] Set initial KB for business #{business.id}"
    else
      updated_kb = KbMerger.merge(kb, suggestion.suggested_update, business: business, caller_tag: "apply_kb_suggestion")
      business.update!(knowledge_base: updated_kb)
      Rails.logger.info "[ApplyKbSuggestion] Merged suggestion #{suggestion.id} into KB for business #{business.id}"
    end

    # Sync bookable resources if KB changed (not for temporary notes)
    SyncBookableResourcesJob.perform_later(business.id) unless suggestion.temporary?

    notify_owner_success(business, suggestion)
  rescue StandardError => e
    # Fall back to append if AI merge fails
    Rails.logger.warn "[ApplyKbSuggestion] AI merge failed, falling back to append: #{e.message}"
    business = suggestion.business
    kb = business.knowledge_base.to_s
    business.update!(knowledge_base: "#{kb}\n\n#{suggestion.suggested_update}")
  end

  private

  # Send a brief confirmation to the owner so they know the KB was updated.
  def notify_owner_success(business, suggestion)
    locale = business.preferred_language&.to_sym || :en
    locale = :en unless I18n.available_locales.include?(locale)

    key = suggestion.temporary? ? "sms.kb_temp_updated" : "sms.kb_updated"
    body = I18n.t(key, fact: suggestion.suggested_update.truncate(100), locale: locale)

    case business.notification_channel
    when "whatsapp"
      whatsapp_configured = ENV["WHATSAPP_PROVIDER"] == "twilio" ? ENV["TWILIO_ACCOUNT_SID"].present? : ENV["WHATSAPP_PHONE_NUMBER_ID"].present?
      return unless whatsapp_configured
      Outbound::BaseAdapter.whatsapp_adapter.send_text(to: business.notification_number, body: body)
    when "telegram"
      return if ENV["TELEGRAM_BOT_TOKEN"].blank?
      Outbound::TelegramAdapter.new.send_text(chat_id: business.telegram_chat_id, text: body)
    when "sms"
      return if ENV["TWILIO_ACCOUNT_SID"].blank?
      twilio_client.messages.create(from: twilio_phone_number, to: business.notification_number, body: body)
    end
  rescue StandardError => e
    Rails.logger.warn "[ApplyKbSuggestion] Failed to notify owner: #{e.message}"
  end

  # Remove expired temporary notes using AI. Returns the pruned notes string.
  # Best-effort — returns the original if AI fails.
  def prune_expired_notes(notes, business)
    return notes if notes.blank?

    provider = Brain.default_provider
    today = Date.current.strftime("%B %-d, %Y")

    response = provider.draft(
      prompt: <<~PROMPT,
        Today's date: #{today}

        Current temporary notes:
        #{notes}

        Remove any notes whose date has clearly passed (expired). Keep notes that are still active or have no clear expiry date. Output ONLY the remaining notes as a bulleted list (each line starting with "- "). If all notes are expired, output exactly: NONE
      PROMPT
      system: "You are a helpful assistant that prunes expired temporary notes."
    )
    AI::UsageLogger.log(business: business, caller: "prune_temporary_notes", response: response)

    result = response.text.to_s.strip
    result == "NONE" ? "" : result
  rescue => e
    Rails.logger.warn "[ApplyKbSuggestion] TN pruning failed: #{e.message}"
    notes
  end

end
