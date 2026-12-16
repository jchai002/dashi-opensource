# Quickly stores voice turns in shared chat and queues owner-only fact extraction.
# No model call or voice shutdown is allowed to block the transcript HTTP request.
module Onboarding
  class VoiceTranscriptService
    MAX_LENGTH = 16_000
    class InvalidTranscript < StandardError; end
    class NotEligible < StandardError; end

    def save(user:, business:, content:, assistant_content: nil, turn_id: nil, interrupted: false)
      unless content.is_a?(String) && content.strip.present? && content.length <= MAX_LENGTH && content.bytesize <= MAX_LENGTH * 4
        raise InvalidTranscript
      end
      if !assistant_content.nil? && (!assistant_content.is_a?(String) || assistant_content.length > MAX_LENGTH || assistant_content.bytesize > MAX_LENGTH * 4)
        raise InvalidTranscript
      end
      raise InvalidTranscript if turn_id && !turn_id.to_s.match?(/\A[0-9a-f-]{36}\z/)
      raise NotEligible unless user && business && business.user_id == user.id

      # Use the owner's row only for short transcript deduplication. Locking the
      # business here would wait behind its background model/extraction work.
      user.with_lock(requires_new: true) do
        business.reload
        raise NotEligible if business.user_id != user.id || business.onboarded_at.present?
        text = content.strip
        # Match the existing chat's short duplicate-submit window. The lock also
        # serializes simultaneous saves; this is not a durable session registry.
        previous = if turn_id
          business.assistant_messages.where(role: "user", channel: "voice").where("tool_data ->> 'voice_turn_id' = ?", turn_id).first
        else
          business.assistant_messages.where(role: "user", channel: "voice", content: text)
            .where("updated_at > ?", 10.seconds.ago).order(:updated_at).last
        end
        next previous if previous

        # Capture context before storing this turn's generated reply. Skip
        # interrupted replies, which may contain an unfinished/new question.
        preceding = business.assistant_messages.where(role: "assistant").order(created_at: :desc, id: :desc).limit(8)
          .detect { |item| !item.tool_data.is_a?(Hash) || !item.tool_data["voice_interrupted"] }
        question_context = preceding&.content&.truncate_bytes(2000)
        metadata = { "voice_question_context" => question_context }
        metadata["voice_turn_id"] = turn_id if turn_id
        message = business.assistant_messages.create!(role: "user", channel: "voice", content: text, tool_data: metadata)
        if assistant_content.present?
          business.assistant_messages.create!(role: "assistant", channel: "voice", content: assistant_content.strip,
            tool_data: { "voice_reply_to" => message.id, "voice_interrupted" => interrupted == true })
        end
        unless ExtractKnowledgeJob.perform_later(business.id, voice_message_id: message.id)
          raise ActiveJob::EnqueueError, "Could not queue voice extraction"
        end
        message
      end
    end
  end
end
