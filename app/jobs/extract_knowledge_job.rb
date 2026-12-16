# Runs KB and TN extraction in the background after each business assistant
# exchange. Prevents blocking the UI while the AI processes the full
# conversation history. Also triggers SyncBookableResourcesJob if the KB changed.
class ExtractKnowledgeJob < ApplicationJob
  include AsyncFlash
  queue_as :default

  # Only one extraction per business at a time — later messages supersede earlier ones.
  limits_concurrency to: 1, key: ->(business_id, **) {
    "extract_knowledge:#{business_id}"
  }

  def perform(business_id, voice_message_id: nil)
    business = Business.find(business_id)
    service = OnboardingAgentService.new
    if voice_message_id
      message = business.assistant_messages.find_by!(id: voice_message_id, role: "user", channel: "voice")
      service.extract_knowledge(business, confirmed_content: message.content,
        question_context: message.tool_data&.fetch("voice_question_context", nil))
    else
      service.extract_knowledge(business)
    end

    # Push updated KB/TN to the browser via Turbo Stream
    business.reload
    broadcast_kb_update(business)
  rescue StandardError => error
    if voice_message_id && business
      Rails.error.report(error, handled: true, source: "onboarding.voice_extraction")
      broadcast_toast(business, I18n.t("voice_onboarding.extraction_failed", locale: business.preferred_language),
        type: :error, stream: [business, :kb_preview])
    end
    raise
  end

  private

  def broadcast_kb_update(business)
    stream = [business, :kb_preview]

    # Replace the entire KB+TN panel as one unit (fixes layout issues)
    Turbo::StreamsChannel.broadcast_replace_to(
      stream, target: "kb_panel",
      partial: "business_assistant/kb_panel",
      locals: { business: business }
    )

    # Hide the spinner overlay
    Turbo::StreamsChannel.broadcast_replace_to(
      stream, target: "kb_loading",
      html: '<div id="kb_loading" class="hidden"></div>'
    )
  end
end
