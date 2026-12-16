# Recovers committed outbox rows missed by enqueueing and flags abandoned sends for reconciliation.
class RecoverOutboundDeliveriesJob < ApplicationJob
  queue_as :default

  def perform
    OutboundDelivery.sending.where("claimed_at < ?", 10.minutes.ago).find_each do |delivery|
      changed = delivery.with_lock do
        next false unless delivery.sending? && delivery.claimed_at < 10.minutes.ago

        delivery.update!(status: :unknown, error_type: "AbandonedDelivery")
        delivery.message.update!(status: :send_failed)
        true
      end
      NotifySendFailureJob.perform_later(delivery.message_id) if changed
    end
    OutboundDelivery.due.find_each(&:enqueue_delivery)
  end
end
