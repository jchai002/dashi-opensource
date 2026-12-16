# Dashboard for the current user's business. Scoped — each user can only
# view and edit their own business.
class BusinessesController < ApplicationController
  include BusinessDashboard

  before_action :require_auth
  before_action :set_business, only: [:show, :edit, :update, :set_default_posting_target, :set_monitored, :unlink_telegram, :telegram_status, :bulk_reply_reviews]

  def index
    redirect_to business_path(current_business)
  end

  def show
    messages_page = [params.fetch(:messages_page, 1).to_i, 1].max
    comments_page = [params.fetch(:comments_page, 1).to_i, 1].max
    reviews_page = [params.fetch(:reviews_page, 1).to_i, 1].max
    load_dashboard_data(messages_page: messages_page, comments_page: comments_page, reviews_page: reviews_page)
  end

  def edit
    # Ensure a Telegram deep link is always available for linking
    @business.generate_telegram_link_token! unless @business.telegram_link_token.present?
    @kb_suggestions = @business.kb_suggestions.where(status: :pending).order(:created_at)
    @expired_kb_suggestions = @business.kb_suggestions.where(status: :expired).order(created_at: :desc)
  end

  def update
    if @business.update(business_params)
      # Sync bookable resources when KB changes (staff, tables, rooms, etc.)
      SyncBookableResourcesJob.perform_later(@business.id) if @business.saved_change_to_knowledge_base?

      respond_to do |format|
        format.turbo_stream { render :update }
        format.html { redirect_to edit_business_path(@business), notice: t("flash.business_updated") }
        format.json { head :ok }
      end
    else
      error_msg = @business.errors.full_messages.to_sentence
      @business.reload # snap back to saved values

      respond_to do |format|
        format.turbo_stream do
          render turbo_stream: turbo_stream.append("async_flash",
            partial: "businesses/toast", locals: { message: error_msg, type: "error" })
        end
        format.html { render :edit, status: :unprocessable_entity }
        format.json { head :unprocessable_entity }
      end
    end
  end

  # PATCH /businesses/:id/set_default_posting_target
  # Sets which connection is the default target for cross-posting on a given platform.
  # Used on the edit page.
  def set_default_posting_target
    conn = @business.platform_connections.active.find(params[:connection_id])
    conn.set_as_default_posting_target!
    @business.platform_connections.reset
    @fb_conns = @business.platform_connections.active.where(platform: "facebook").order(:id).to_a
    @ig_conns = @business.platform_connections.active.where(platform: "instagram").order(:id).to_a
    @conn_name = conn.credentials["name"] || conn.platform_asset_id

    # Collect adaptations for the changed platform so cross-post cards can live-update
    @affected_adaptations = ContentAdaptation
      .joins(cross_post: :business)
      .where(businesses: { id: @business.id }, target_platform: conn.platform)
      .where.not(cross_posts: { status: "posted" })
      .includes(cross_post: :business)

    # When called from a page with return_to (e.g. generated_posts show),
    # always redirect so Turbo can follow and extract the matching turbo_frame.
    if params[:return_to].present? && params[:return_to].match?(%r{\A/[^/]})
      redirect_to params[:return_to], notice: t("flash.default_page_set", name: @conn_name)
      return
    end

    respond_to do |format|
      format.turbo_stream { render :set_default_posting_target }
      format.html { redirect_to business_path(@business), notice: t("flash.default_page_set", name: @conn_name) }
    end
  end

  # PATCH /businesses/:id/set_monitored
  # Sets which connection Dashi monitors for incoming messages on a platform.
  # Used on the show page — separate from cross-post default.
  def set_monitored
    conn = @business.platform_connections.active.find(params[:connection_id])

    @business.platform_connections.active
      .where(platform: conn.platform)
      .where.not(id: conn.id)
      .update_all(monitored: false)
    conn.update!(monitored: true)

    @business.platform_connections.reset
    @fb_conns = @business.platform_connections.active.oauth.where(platform: "facebook").order(:id).to_a
    @monitored_conn = @fb_conns.find(&:monitored?)
    @conn_name = conn.credentials["name"] || conn.platform_asset_id

    respond_to do |format|
      format.turbo_stream { render :set_monitored }
      format.html { redirect_to business_path(@business), notice: t("flash.now_monitoring", name: @conn_name) }
    end
  end

  # GET /businesses/:id/telegram_status — turbo frame for live Telegram link status
  def telegram_status
    @business.generate_telegram_link_token! unless @business.telegram_link_token.present? || @business.telegram_linked?
    render partial: "businesses/telegram_status", locals: { business: @business }, layout: false
  end

  # DELETE /businesses/:id/unlink_telegram
  # Disconnects the linked Telegram account so the owner can re-link a different one.
  def unlink_telegram
    if @business.notification_channel == "telegram"
      redirect_to edit_business_path(@business), alert: t("businesses.edit.telegram_unlink_blocked")
      return
    end

    @business.update!(
      telegram_chat_id: nil, telegram_linked_at: nil, telegram_link_token: nil,
      notification_address: "telegram:pending:#{@business.id}"
    )
    @business.generate_telegram_link_token!

    respond_to do |format|
      format.turbo_stream {
        render turbo_stream: turbo_stream.replace(
          "telegram_status",
          partial: "businesses/telegram_status",
          locals: { business: @business }
        )
      }
      format.html { redirect_to edit_business_path(@business), notice: t("businesses.edit.telegram_unlinked") }
    end
  end

  # POST /businesses/:id/bulk_reply_reviews — draft & send replies to all unanswered Google reviews
  def bulk_reply_reviews
    BulkReplyReviewsJob.perform_later(@business.id)

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.append("async_flash",
          partial: "businesses/toast",
          locals: { message: t("flash.bulk_reviews_started") })
      end
      format.html { redirect_to business_path(@business), notice: t("flash.bulk_reviews_started") }
    end
  end

  private

  # Only allow access to the current user's own business.
  def set_business
    @business = current_business
    unless @business && @business.id == params[:id].to_i
      redirect_to root_path, alert: t("flash.access_denied")
    end
  end

  # Returns a warning string if the notification channel being saved has no
  # corresponding number/link, or nil if everything is ok.
  def channel_missing_number
    channel = params.dig(:business, :notification_channel)
    return nil unless channel.present?

    sms = params.dig(:business, :sms_number).presence || @business.sms_number
    whatsapp = params.dig(:business, :whatsapp_number).presence || @business.whatsapp_number

    case channel
    when "sms"
      return t("businesses.edit.sms_channel_warning") if sms.blank?
      return t("businesses.edit.phone_format_hint") unless Business.valid_phone?(sms)
      return t("businesses.edit.sms_us_only_warning") unless sms.start_with?("+1")
    when "whatsapp"
      return t("businesses.edit.whatsapp_channel_warning") if whatsapp.blank?
      return t("businesses.edit.phone_format_hint") unless Business.valid_phone?(whatsapp)
    when "telegram"
      return t("businesses.edit.telegram_channel_warning") unless @business.telegram_linked?
    end
    nil
  end

  def business_params
    params.require(:business).permit(
      :name, :owner_name, :preferred_language,
      :notification_channel, :notification_address,
      :sms_number, :whatsapp_number,
      :knowledge_base, :temporary_notes, :timezone,
      :facebook_page_id, :facebook_page_token,
      :auto_reply_facebook, :auto_reply_instagram, :auto_reply_google,
      :notifications_enabled, :require_booking_approval
    )
  end
end
