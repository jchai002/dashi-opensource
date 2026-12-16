# Dashboard controller for AI-generated posts. Handles media selection from
# the library, inline photo uploads (auto-saved to media library), post
# generation triggering, caption editing, and multi-platform generation.
class GeneratedPostsController < ApplicationController
  before_action :require_auth
  before_action :set_item, only: [:show, :show_content, :destroy, :update_caption, :regenerate, :generate_for_platform, :publish, :mark_posted]

  def index
    @items = current_business.generated_posts.recent.limit(50)
    @has_media = current_business.media_items.exists?
  end

  MEDIA_PICKER_PER_PAGE = 20

  def new
    @item = current_business.generated_posts.new
    scope = current_business.media_items.recent.with_attached_file
    @media_items = scope.limit(MEDIA_PICKER_PER_PAGE)
    @has_more_media = scope.count > MEDIA_PICKER_PER_PAGE
  end

  # Creates a GeneratedPost record with selected media items and kicks off the
  # AI pipeline (analyze → plan → render) via GeneratePostJob.
  # Photos are already in the media library (uploaded inline via AJAX or picked
  # from the existing library) — IDs arrive as hidden fields.
  def create
    result = GeneratedPosts::Creator.call(
      business: current_business,
      attributes: create_params,
      media_item_ids: params.dig(:generated_post, :media_item_ids)
    )
    @item = result.post

    if result.success?
      redirect_to generated_post_path(@item), notice: t("flash.post_generating")
    elsif result.billing_limit_exceeded?
      handle_billing_limit_exceeded(result.billing_error)
    else
      redirect_to new_generated_post_path, alert: result.errors.join(", ")
    end
  end

  # Quick create: AI picks photos from the media library automatically.
  # Only needs platform + content_type — no photo picker, no prompt.
  def quick_create
    result = GeneratedPosts::QuickCreator.call(
      business: current_business,
      platform: params[:platform],
      content_type: params[:content_type] || "slideshow"
    )
    @item = result.post

    if result.success?
      redirect_to generated_post_path(@item), notice: t("flash.post_generating")
    elsif result.billing_limit_exceeded?
      handle_billing_limit_exceeded(result.billing_error)
    else
      redirect_to generated_posts_path, alert: result.errors.join(", ")
    end
  end

  def show
  end

  def show_content
    render partial: "generated_posts/show_content", locals: { item: @item }
  end

  def destroy
    @item.destroy
    redirect_to generated_posts_path, notice: t("flash.post_deleted")
  end

  # Owner edits the AI-generated title, caption, and hashtags.
  def update_caption
    GeneratedPosts::CaptionUpdater.call(post: @item, params: params.permit(:title, :post_body, :hashtags))
    redirect_to generated_post_path(@item), notice: t("flash.caption_updated")
  end

  # Restart failed generation or revise a ready post with optional owner feedback.
  def regenerate
    return redirect_to generated_post_path(@item), alert: t("flash.post_not_ready") unless @item.ready? || @item.failed?

    Billing::UsageLimiter.consume!(
      current_business,
      category: :content_action,
      source: "generated_posts.regenerate",
      reference: @item,
      metadata: { platform: @item.platform, content_type: @item.content_type }
    )
    # A failed revision should retry the owner's original feedback.
    feedback = @item.failed? ? @item.owner_feedback : nil
    @item.update!(status: :analyzing, owner_feedback: params[:feedback].presence || feedback)
    GeneratePostJob.perform_later(@item.id)
    redirect_to generated_post_path(@item), notice: t("flash.post_regenerating")
  end

  # Publish post directly to the platform via API (FB/IG with OAuth).
  def publish
    unless @item.ready?
      return redirect_to generated_post_path(@item), alert: t("flash.post_not_ready")
    end

    if @item.publishing?
      return redirect_to generated_post_path(@item), alert: t("flash.publish_in_progress")
    end

    platform = @item.platform
    unless %w[facebook instagram].include?(platform)
      return redirect_to generated_post_path(@item), alert: t("flash.publish_unsupported")
    end

    conn = current_business.cross_post_connection(platform)
    unless conn&.oauth?
      return redirect_to generated_post_path(@item), alert: t("flash.publish_no_oauth")
    end

    @item.update!(publishing: true, publish_error: nil)
    PublishPostJob.perform_later(@item.id)
    redirect_to generated_post_path(@item), notice: t("flash.post_publishing", platform: t("platforms.#{platform}"))
  end

  def mark_posted
    @item.mark_posted!(method: "browser")
    redirect_to generated_post_path(@item), notice: t("flash.marked_as_posted")
  end

  # Generate a new post for a different platform from the same media items.
  def generate_for_platform
    platform = params[:platform]
    unless GeneratedPost::PLATFORMS.include?(platform)
      return redirect_to generated_post_path(@item), alert: t("flash.invalid_platform")
    end

    new_post = nil
    ActiveRecord::Base.transaction do
      new_post = current_business.generated_posts.create!(
        platform: platform,
        title: @item.title,
        content_type: @item.content_type,
        user_prompt: @item.user_prompt
      )

      # Clone media item links to the new record (no re-upload needed)
      @item.post_media_items.each do |pmi|
        new_post.post_media_items.create!(media_item_id: pmi.media_item_id, position: pmi.position)
      end
      Billing::UsageLimiter.consume!(
        current_business,
        category: :content_action,
        source: "generated_posts.generate_for_platform",
        reference: new_post,
        metadata: { source_post_id: @item.id, platform: platform, content_type: new_post.content_type }
      )
    end

    GeneratePostJob.perform_later(new_post.id)
    redirect_to generated_post_path(new_post), notice: t("flash.post_generating_for", platform: t("platforms.#{platform}"))
  end

  private

  def set_item
    @item = current_business.generated_posts.find(params[:id])
  end

  def create_params
    params.require(:generated_post).permit(:platform, :title, :content_type, :user_prompt)
  end

end
