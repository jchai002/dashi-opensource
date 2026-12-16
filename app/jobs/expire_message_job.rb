# Auto-expires unanswered drafts after 24 hours. Scheduled by SendNotificationJob.
# Prevents stale messages from clogging the notification queue forever.
# After expiring, unblocks the sequential queue by sending the next pending draft.
class ExpireMessageJob < ApplicationJob
  include MessageActions

  queue_as :default

  def perform(message_id)
    message = Message.find(message_id)
    return unless message.pending_approval?

    message.update!(status: :expired)
    resolve_batch_siblings(message, :expired)
    notify_next_pending(message.business)
  end
end
