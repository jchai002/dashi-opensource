# Triggered when the owner replies with custom text instead of "1" or "2".
# Re-runs Brain with the owner's feedback to generate an improved draft,
# then re-sends the notification for another round of approval.
class ReviseDraftJob < ApplicationJob
  queue_as :default

  retry_on StandardError, wait: :polynomially_longer, attempts: 3 do |job, error|
    message = Message.find_by(id: job.arguments.first)
    if message&.revising?
      message.update!(status: :pending_approval)
      Rails.logger.error "[ReviseDraftJob] Exhausted retries for message #{message.id}: #{error.class} — #{error.message}"
    end
  end

  discard_on Billing::LimitExceeded do |job, error|
    message = Message.find_by(id: job.arguments.first)
    if message&.revising?
      message.update!(status: :pending_approval)
      Rails.logger.info "[ReviseDraftJob] Billing limit reached for message #{message.id}: #{error.message}"
    end
  end

  def perform(message_id)
    message = Message.find(message_id)
    return unless message.revising?

    Brain.new.revise_draft(message)

    SendNotificationJob.perform_later(message.id)
  end
end
