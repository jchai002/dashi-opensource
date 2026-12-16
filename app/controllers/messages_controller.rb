# Allows approving AI-drafted responses directly from the dashboard,
# bypassing the SMS/WhatsApp approval flow. Useful for demos and testing.
class MessagesController < ApplicationController
  include MessageActions

  before_action :require_auth
  before_action :set_message
  rescue_from OutboundDelivery::Unresolved do
    redirect_back fallback_location: root_path, alert: t("flash.delivery_unresolved")
  end

  def approve
    unless @message.pending_approval?
      redirect_back fallback_location: root_path, alert: t("flash.message_not_pending")
      return
    end

    reply = params[:reply_text].presence || @message.ai_draft
    edited = reply != @message.ai_draft
    @message.update!(status: :approved, owner_response: reply, ai_draft: reply,
                     approved_at: Time.current, draft_edited: edited)
    resolve_batch_siblings(@message, :approved)
    PostResponseJob.perform_later(@message.id)
    notify_next_pending(@message.business)

    redirect_back fallback_location: business_path(@message.conversation.business),
                  notice: t("flash.response_approved")
  end

  def reject
    unless @message.pending_approval? || @message.send_failed?
      redirect_back fallback_location: root_path, alert: t("flash.message_not_pending")
      return
    end

    @message.update!(status: :rejected)
    resolve_batch_siblings(@message, :rejected)
    notify_next_pending(@message.business)

    redirect_back fallback_location: business_path(@message.conversation.business),
                  notice: t("flash.response_rejected")
  end

  # POST /messages/:id/draft — manually trigger AI draft for a review
  def draft
    @message.start_reply_revision!(status: :unprocessed) if @message.sent? || @message.rejected? || @message.expired? || @message.draft_failed? || @message.no_response?
    DraftResponseJob.perform_later(@message.id)

    redirect_back fallback_location: business_path(@message.conversation.business),
                  notice: t("flash.draft_requested")
  end

  # POST /messages/:id/update_reply — manually edit a sent Google review reply
  def update_reply
    unless @message.sent? || @message.approved?
      redirect_back fallback_location: root_path, alert: t("flash.reply_not_editable")
      return
    end

    @message.start_reply_revision!(status: :approved, owner_response: params[:reply_text], ai_draft: params[:reply_text])
    PostResponseJob.perform_later(@message.id)

    redirect_back fallback_location: business_path(@message.conversation.business),
                  notice: t("flash.reply_updated")
  end

  # POST /messages/:id/delete_reply — remove reply from Google
  def delete_reply
    conversation = @message.conversation
    business = conversation.business
    google_conn = business.google_connection

    account_id = google_conn.credentials["account_id"]
    location_id = google_conn.platform_asset_id
    review_name = "#{account_id}/#{location_id}/reviews/#{conversation.platform_conversation_id}"

    GoogleBusinessApi.new(google_conn).delete_review_reply(review_name)
    @message.update!(status: :rejected, owner_response: nil)

    redirect_back fallback_location: business_path(business),
                  notice: t("flash.reply_deleted")
  end

  # POST /messages/:id/retry_send — re-queue a failed message for sending.
  def retry_send
    if @message.outbound_delivery&.unknown?
      redirect_back fallback_location: root_path, alert: t("flash.delivery_unknown")
      return
    end

    unless @message.send_failed?
      redirect_back fallback_location: root_path, alert: t("flash.message_not_failed")
      return
    end

    @message.update!(status: :approved)
    PostResponseJob.perform_later(@message.id)

    redirect_back fallback_location: business_path(@message.conversation.business),
                  notice: t("flash.retry_queued")
  end

  # POST /messages/:id/update_draft — save manual edits to the draft without approving.
  def update_draft
    @message.update!(ai_draft: params[:reply_text])

    redirect_back fallback_location: business_path(@message.conversation.business),
                  notice: t("flash.draft_updated")
  end

  # POST /messages/:id/report_draft — owner flags a draft as bad, with optional explanation.
  # Two entry points:
  # 1. Thumbs down click (no params) → saves "thumbs_down" as the signal
  # 2. Feedback form submit (with feedback text) → updates with explanation
  def report_draft
    feedback = params[:feedback].presence || "thumbs_down"
    @message.update!(draft_feedback: feedback)

    redirect_back fallback_location: business_path(@message.conversation.business),
                  notice: t("flash.draft_feedback_received")
  end

  # POST /messages/:id/redraft — regenerate AI draft, optionally with feedback.
  def redraft
    feedback = params[:feedback].presence

    if feedback
      @message.update!(status: :revising, owner_response: feedback, owner_raw_input: feedback, draft_feedback: nil)
      ReviseDraftJob.perform_later(@message.id)
    else
      @message.update!(status: :pending_draft, ai_draft: nil, draft_feedback: nil)
      DraftResponseJob.perform_later(@message.id)
    end

    redirect_back fallback_location: business_path(@message.conversation.business),
                  notice: t("flash.ai_redrafting")
  end

  private

  # Scopes message lookup to the current user's business.
  # Raises RecordNotFound (handled by ApplicationController) if the message
  # doesn't belong to this business.
  def set_message
    @message = Message.joins(conversation: :business)
      .where(businesses: { id: current_business.id })
      .find(params[:id])
  end
end
