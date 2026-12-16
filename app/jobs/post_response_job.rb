# Prepares a durable customer delivery after approval, atomically including any booking changes.
class PostResponseJob < ApplicationJob
  queue_as :default

  # Retry transient failures with polynomial backoff. After 3 attempts,
  # mark as failed, notify owner (non-blocking), and move to next message.
  retry_on StandardError, wait: :polynomially_longer, attempts: 3 do |job, error|
    message = Message.find(job.arguments.first)
    message.update!(status: :send_failed)
    Rails.logger.error "[PostResponseJob] Exhausted retries for message #{message.id}: #{error.class} — #{error.message}"

    # Info-only notification — waits until draft queue clears, doesn't block
    NotifySendFailureJob.perform_later(message.id)

    # Unblock the queue — move to next pending message
    next_msg = Message.next_pending_for(message.business).first
    SendNotificationJob.perform_later(next_msg.id) if next_msg
  end

  def perform(message_id, notify_owner: true)
    message = Message.find(message_id)
    return unless message.approved?

    delivery = ApprovedReply.new.prepare!(message, notify_owner: notify_owner)
    return unless delivery
    newly_created = delivery.previously_new_record?
    delivery.with_lock do
      if delivery.failed?
        delivery.update!(status: :pending, attempts: 0, next_attempt_at: Time.current, error_type: nil)
      elsif delivery.unknown?
        message.update!(status: :send_failed)
      end
    end
    # New rows enqueue after commit. Existing pending rows can recover a missed enqueue.
    delivery.enqueue_delivery if delivery.pending? && !newly_created
  rescue ApprovedBooking::InvalidPlan, BookingOperations::ConflictError, ActiveRecord::RecordInvalid => error
    message.reload.update!(status: :send_failed)
    Rails.error.report(error, handled: true, source: "reply.prepare")
    NotifySendFailureJob.perform_later(message.id)
  end
end
