# Delivers any approved customer reply outside its transaction, without replaying uncertain effects.
class DeliverOutboundReplyJob < ApplicationJob
  queue_as :default

  def perform(delivery_id)
    delivery = OutboundDelivery.find(delivery_id)
    claimed = delivery.with_lock do
      next false unless delivery.pending? && delivery.next_attempt_at <= Time.current

      delivery.update!(status: :sending, attempts: delivery.attempts + 1, claimed_at: Time.current)
      true
    end
    return unless claimed

    message = delivery.message
    adapter = Outbound::ReplyAdapter.for(message)
    remote_reference = adapter.deliver_reply(message, text: delivery.body)
    raise "Missing platform acknowledgement" if remote_reference.blank?

    delivery.with_lock do
      delivery.update!(status: :sent, remote_reference: remote_reference, delivered_at: Time.current, error_type: nil)
      message.update!(status: :sent)
    end
    if delivery.notify_owner? && message.notified_at.nil?
      NotifyAutoReplyJob.perform_later(message.id, delivery_id: delivery.id)
    end
    if message.original_ai_draft.present? && message.original_ai_draft != delivery.body
      AnalyzeEditJob.perform_later(message.id, delivery_id: delivery.id)
    end
  rescue Outbound::DeliveryRejected => error
    if error.retryable && delivery.attempts < 3
      delivery.update!(status: :pending, error_type: error.class.name,
        next_attempt_at: 1.minute.from_now, claimed_at: nil)
      self.class.set(wait: 1.minute).perform_later(delivery.id)
    else
      stop_delivery!(delivery, :failed, error)
    end
  rescue StandardError => error
    raise unless claimed
    # Once the acceptance is durable, an ancillary notification failure cannot undo it.
    raise if delivery.reload.sent?

    stop_delivery!(delivery, :unknown, error)
  end

  private

  def stop_delivery!(delivery, status, error)
    delivery.with_lock do
      delivery.update!(status: status, error_type: error.class.name)
      delivery.message.update!(status: :send_failed)
    end
    Rails.error.report(error, handled: true, source: "reply.delivery")
    NotifySendFailureJob.perform_later(delivery.message_id)
  end
end
