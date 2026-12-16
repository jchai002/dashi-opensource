# A single message in a conversation. Tracks the full AI draft lifecycle:
#   unprocessed → pending_draft → pending_approval → approved → sent
#                                        ↓                ↓
#                                     revising         rejected
#                                        ↓                ↓
#                                  pending_approval    expired (via ExpireMessageJob after 24h)
#
# unprocessed: message received, batch window still open (waiting for rapid-fire messages)
# pending_draft: batch window closed, AI is generating a draft
#
# Key fields:
#   content        — the customer's original message
#   ai_draft       — Brain's generated response
#   owner_response — owner's revision text (when they reply with custom text instead of "1" or "2")
#   notified_at    — when the owner was SMS/WhatsApp-notified (nil = still queued)
class Message < ApplicationRecord
  include LocalizedBroadcasting

  belongs_to :conversation
  has_one :business, through: :conversation
  has_many :outbound_deliveries, dependent: :destroy

  # An edited Google reply is a new delivery version; retries reuse the current one.
  def outbound_delivery
    outbound_deliveries.find_by(purpose: "customer_reply", version: reply_version)
  end

  # Google reply edits are new intents. An unresolved send must finish or be reconciled first.
  def start_reply_revision!(attributes)
    with_lock do
      delivery = outbound_delivery
      if delivery && !delivery.sent? && !delivery.failed?
        raise OutboundDelivery::Unresolved, "Resolve the existing reply delivery first"
      end
      update!(attributes.merge(reply_version: reply_version + 1))
    end
  end

  # How long a notification waits for the owner to respond before auto-expiring.
  NOTIFICATION_EXPIRY = 8.hours

  # Older inbound siblings that haven't reached a terminal state. Resolved
  # (marked expired) when a newer message in the batch is approved/rejected,
  # so stale drafts and pending messages don't linger with a spinner.
  TERMINAL_STATUSES = %w[sent rejected expired no_response].freeze

  enum :direction, { inbound: 0, outbound: 1 }
  # Lifecycle: unprocessed → pending_draft → pending_approval → approved → sent
  #                               ↓                 ↓                          ↓
  #                          draft_failed        revising                 send_failed
  #                                                 ↓
  #                                           pending_approval → rejected / expired
  #                               ↓
  #                          no_response (AI determined no reply needed)
  enum :status, {
    unprocessed: 0,
    pending_draft: 1,
    draft_failed: 2,
    pending_approval: 3,
    revising: 4,
    approved: 5,
    rejected: 6,
    expired: 7,
    sent: 8,
    send_failed: 9,
    no_response: 10
  }

  validates :content, presence: true, if: :inbound?

  scope :pending, -> { where(status: :pending_approval) }
  scope :recent_in_conversation, -> { order(created_at: :desc).limit(30) }

  # All messages belonging to a given business (joins through conversation).
  scope :for_business, ->(business) {
    joins(conversation: :business).where(businesses: { id: business.id })
  }

  # Oldest un-notified pending_approval message for a business (used to send next draft).
  scope :next_pending_for, ->(business) {
    for_business(business)
      .where(status: :pending_approval)
      .where(notified_at: nil)
      .where.not(ai_draft: nil)
      .order(created_at: :asc)
  }

  # Messages the owner was notified about but hasn't acted on yet.
  scope :active_notifications_for, ->(business) {
    for_business(business)
      .where(status: :pending_approval)
      .where.not(notified_at: nil)
  }

  # True when the owner already has an unresolved notification. Used by notification
  # jobs to avoid flooding the owner — only one active notification at a time.
  def self.owner_has_active_notification?(business, exclude_message: nil)
    scope = active_notifications_for(business)
    scope = scope.where.not(id: exclude_message.id) if exclude_message
    scope.exists?
  end

  # Failed messages waiting for the owner to be notified about the failure.
  scope :next_failed_for, ->(business) {
    for_business(business)
      .where(status: :send_failed)
      .where(notified_at: nil)
      .order(created_at: :asc)
  }

  # -- Batch helpers -----------------------------------------------------------
  # DraftResponseJob batches rapid-fire customer messages into a single draft.
  # The latest message gets the ai_draft; older ones are "covered" (no draft).
  # These helpers find covered siblings by looking back to the previous draft
  # boundary in the conversation, matching how DraftResponseJob actually works.

  # Content of earlier customer messages covered by this draft (for display).
  def batched_customer_contents
    conversation.messages
      .where(direction: :inbound)
      .where.not(id: id)
      .where("created_at > ?", prev_batch_boundary)
      .where("created_at < ?", created_at)
      .order(:created_at)
      .pluck(:content)
  end


  def batch_siblings_pending
    conversation.messages
      .where(direction: :inbound)
      .where.not(status: TERMINAL_STATUSES)
      .where("created_at > ?", prev_batch_boundary)
      .where("created_at < ?", created_at)
  end

  # Push live updates to the dashboard when any message card changes.
  # New records are prepended to the list; updates replace the existing card.
  # Routes to the correct partial and stream based on platform.
  after_commit :broadcast_card_insert, on: :create, unless: :unprocessed?
  after_commit :broadcast_card_update, on: :update

  private

  # The timestamp of the most recent previous draft in this conversation.
  # Everything between this boundary and the current message was batched.
  def prev_batch_boundary
    conversation.messages
      .where(direction: :inbound)
      .where.not(ai_draft: nil)
      .where("created_at < ?", created_at)
      .maximum(:created_at) || Time.at(0)
  end

  def broadcast_card_insert
    return unless conversation

    broadcast_in_locale do
      stream, target, partial, card_type = broadcast_config(:prepend)
      Turbo::StreamsChannel.broadcast_prepend_to(
        stream, target: target, partial: partial,
        locals: { message: self, conversation: conversation, card_type: card_type }
      )
    end
  end

  def broadcast_card_update
    return unless conversation

    # DMs and comments transition from unprocessed (invisible on dashboard)
    # to pending_draft (visible) — prepend a new card. Reviews are always
    # visible regardless of status, so always replace in place.
    if status_previously_was == "unprocessed" && !google_review?
      broadcast_card_insert
    else
      broadcast_in_locale do
        stream, target, partial, card_type = broadcast_config(:replace)
        Turbo::StreamsChannel.broadcast_replace_to(
          stream, target: target, partial: partial,
          locals: { message: self, conversation: conversation, card_type: card_type }
        )
      end
    end
  end

  def google_review?
    conversation&.platform == "google"
  end

  # Returns [stream, target, partial, locals] based on conversation type/platform.
  def broadcast_config(action)
    biz = conversation.business
    partial = "businesses/conversation_card"

    if conversation.comment?
      stream = [biz, :comments]
      card_type = :comment
      target = action == :prepend ? "comments_list" : ActionView::RecordIdentifier.dom_id(self, :comment_card)
    elsif conversation.platform == "google"
      stream = [biz, :google_reviews]
      card_type = :review
      target = action == :prepend ? "google_reviews_list" : ActionView::RecordIdentifier.dom_id(self, :review)
    else
      stream = [biz, :messages]
      card_type = :dm
      target = action == :prepend ? "messages_list" : ActionView::RecordIdentifier.dom_id(self, :message_card)
    end

    [stream, target, partial, card_type]
  end
end
