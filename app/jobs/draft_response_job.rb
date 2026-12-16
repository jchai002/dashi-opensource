# Pipeline step 2: Calls Brain to generate an AI draft for a customer message.
# Runs after the BATCH_WINDOW — messages arrive as unprocessed and stay hidden
# until this job fires. If newer unprocessed messages exist, this job yields
# to the later one. The lead message is promoted to pending_draft (which broadcasts
# the card with a spinner), then Brain generates the draft. Older batched messages
# are marked as covered (pending_approval, no draft) — they're folded into the
# lead message's card via batched_customer_contents.
class DraftResponseJob < ApplicationJob
  queue_as :default

  # Retry transient failures (API errors, timeouts) with exponential backoff.
  # After 3 attempts, mark as failed so the owner sees it on the dashboard.
  retry_on StandardError, wait: :polynomially_longer, attempts: 3 do |job, error|
    message = Message.find_by(id: job.arguments.first)
    if message && !message.sent? && !message.approved?
      message.update!(status: :draft_failed)
      Rails.logger.error "[DraftResponseJob] Exhausted retries for message #{message.id}: #{error.class} — #{error.message}"
    end
  end

  discard_on Billing::LimitExceeded do |job, error|
    message = Message.find_by(id: job.arguments.first)
    if message && !message.sent? && !message.approved?
      message.update!(status: :draft_failed)
      Rails.logger.info "[DraftResponseJob] Billing limit reached for message #{message.id}: #{error.message}"
    end
  end

  def perform(message_id)
    message = Message.find(message_id)
    return unless message.unprocessed? || message.pending_draft?

    conversation = message.conversation

    # On retry, message is already pending_draft — skip batch logic
    unless message.pending_draft?
      # If newer unprocessed messages exist in the same conversation,
      # skip — the later job will handle the full batch.
      newer_pending = conversation.messages
        .where(direction: :inbound, status: :unprocessed)
        .where("created_at > ?", message.created_at)
        .exists?

      return if newer_pending

      # Batch window closed — this is the lead message.
      # Promote to pending_draft (broadcasts card with "Generating draft..." spinner).
      message.update!(status: :pending_draft)

      # Mark older unprocessed messages as covered (no card, no draft)
      conversation.messages
        .where(direction: :inbound, status: :unprocessed)
        .where("id < ?", message.id)
        .update_all(status: Message.statuses[:pending_approval])
    end

    # Generate the AI draft — Brain sees full conversation history
    # (including the earlier batched messages) when building the prompt.
    Brain.new.handle_inbound(message)

    # Brain marked as no-response-needed (e.g. "thanks!", emoji) — skip notification
    message.reload
    return if message.no_response?

    # Force owner approval for bookings if the business requires it
    if message.booking_params.present? && message.business.require_booking_approval?
      SendNotificationJob.perform_later(message.id)
    elsif auto_reply_enabled?(message)
      message.update!(status: :approved, approved_at: Time.current, draft_edited: false)
      PostResponseJob.perform_later(message.id)
    else
      SendNotificationJob.perform_later(message.id)
    end
  end

  private

  # Checks if the business has auto-reply enabled for this message's platform
  # and confidence level. Comments never auto-reply — owner should always
  # review public responses.
  def auto_reply_enabled?(message)
    conversation = message.conversation
    return false if conversation.comment?

    business = conversation.business
    mode = case conversation.platform
           when "facebook"  then business.auto_reply_facebook
           when "instagram" then business.auto_reply_instagram
           when "google"    then business.auto_reply_google
           else 0
           end

    case mode
    when Business::AUTO_REPLY_ALL then true
    when Business::AUTO_REPLY_CONFIDENT then (message.confidence_score || 0) >= 0.9
    else false
    end
  end
end
