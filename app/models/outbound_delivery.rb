# Durable outbox for customer replies across all platforms; unknown sends require reconciliation.
class OutboundDelivery < ApplicationRecord
  class Unresolved < StandardError; end
  belongs_to :message
  attr_readonly :message_id, :body, :booking_ids, :purpose, :version, :notify_owner

  enum :status, { pending: "pending", sending: "sending", sent: "sent", failed: "failed", unknown: "unknown" }
  validates :body, presence: true
  validates :version, numericality: { only_integer: true, greater_than: 0 }

  scope :due, -> { pending.where("next_attempt_at <= ?", Time.current) }
  after_create_commit :enqueue_delivery

  # Operator-only reconciliation after checking the platform. Never infer failure from a timeout.
  def reconcile!(delivered:, remote_reference: nil)
    with_lock do
      raise "Only unknown deliveries can be reconciled" unless unknown?

      if delivered
        update!(status: :sent, delivered_at: Time.current, remote_reference: remote_reference, error_type: nil)
        message.update!(status: :sent)
      else
        update!(status: :pending, attempts: 0, next_attempt_at: Time.current, claimed_at: nil, error_type: nil)
        message.update!(status: :approved)
      end
    end
    enqueue_delivery unless delivered
  end

  def enqueue_delivery
    DeliverOutboundReplyJob.perform_later(id)
  end
end
