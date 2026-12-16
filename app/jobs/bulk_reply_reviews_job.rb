# Drafts and queues durable replies to all unanswered Google reviews for a business.
# Skips owner approval and notifications — auto-approves everything.
# Best-effort: if a single review fails (AI or API), logs it and moves on.
# Respects billing usage limits with headroom — stops early if usage gets close.
class BulkReplyReviewsJob < ApplicationJob
  include AsyncFlash
  queue_as :default

  HEADROOM = 10 # stop if fewer than this many inbox responses remain this period

  def perform(business_id)
    business = Business.find(business_id)
    google_conn = business.google_connection
    return unless google_conn

    unanswered = business.conversations
      .where(platform: "google")
      .joins(:messages)
      .where(messages: { status: :unprocessed })
      .distinct

    replied = 0
    skipped = 0

    unanswered.find_each do |conversation|
      message = conversation.messages.find_by(status: :unprocessed)
      next unless message

      # Check billing quota with headroom before each AI call
      unless has_headroom?(business)
        Rails.logger.info "[BulkReplyReviews] Billing usage headroom reached, stopping early"
        break
      end

      begin
        # Draft via Brain (handles both text reviews and star-only)
        Brain.new.handle_inbound(message)
        message.reload
        next if message.ai_draft.blank?

        message.update!(status: :approved, approved_at: Time.current)
        PostResponseJob.perform_now(message.id, notify_owner: false)
        message.reload.outbound_delivery ? replied += 1 : skipped += 1
      rescue => e
        Rails.logger.warn "[BulkReplyReviews] Failed for message #{message.id}: #{e.message}"
        message.update(status: :send_failed) rescue nil
        skipped += 1
      end

      # Small delay between calls to avoid hammering APIs
      sleep 1
    end

    broadcast_toast(business,
      I18n.t("flash.bulk_reviews_queued", replied: replied, skipped: skipped),
      stream: [ business, :google_reviews ])
  end

  private

  def has_headroom?(business)
    remaining = business.billing_remaining(:inbox_response)
    return true if remaining.nil?

    remaining > HEADROOM
  end
end
