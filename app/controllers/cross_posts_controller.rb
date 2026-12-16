# Managing cross posts — content extracted from social platforms and
# adapted for Western platforms. Supports viewing, triggering adaptations,
# and editing adapted text before posting.
class CrossPostsController < ApplicationController
  before_action :require_auth
  before_action :set_item, only: [:show, :adapt, :update_adaptation, :publish, :mark_posted, :destroy]

  def index
    @items = current_business.cross_posts
      .includes(:content_adaptations)
      .recent
      .limit(50)
  end

  def show
  end

  # POST /cross-posts/:id/adapt
  def adapt
    target = params.require(:target_platform)
    Billing::UsageLimiter.consume!(
      current_business,
      category: :content_action,
      source: "cross_posts.adapt",
      reference: @item,
      metadata: { target_platform: target }
    )
    AdaptContentJob.perform_later(@item.id, target)

    redirect_to cross_post_path(@item),
      notice: t("flash.adapting_for", platform: target.capitalize)
  end

  # POST /cross-posts/:id/publish — publish adaptation via Graph API
  def publish
    adaptation = @item.content_adaptations.find(params[:adaptation_id])

    unless adaptation.ready?
      redirect_to cross_post_path(@item), alert: t("cross_posts.publish.not_ready")
      return
    end

    PublishContentJob.perform_later(adaptation.id)
    redirect_to cross_post_path(@item),
      notice: t("cross_posts.publish.started", platform: t("platforms.#{adaptation.target_platform}"))
  end

  def mark_posted
    adaptation = @item.content_adaptations.find(params[:adaptation_id])
    adaptation.mark_posted!(method: "browser")

    redirect_to cross_post_path(@item), notice: t("flash.marked_as_posted")
  end

  # DELETE /cross-posts/:id
  def destroy
    @item.destroy!
    redirect_to cross_posts_path, notice: t("flash.content_deleted")
  end

  # PATCH /cross-posts/:id/update_adaptation
  def update_adaptation
    adaptation = @item.content_adaptations.find(params[:adaptation_id])
    adaptation.update!(owner_edited_text: params[:owner_edited_text])

    redirect_to cross_post_path(@item),
      notice: t("flash.adaptation_updated", platform: adaptation.target_platform.capitalize)
  end

  private

  def set_item
    @item = current_business.cross_posts
      .includes(:content_adaptations)
      .find(params[:id])
  end
end
