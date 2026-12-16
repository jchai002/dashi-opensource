# Lists and controls generated post creation for the mobile app.
class Api::Mobile::V1::GeneratedPostsController < Api::Mobile::V1::BaseController
  PER_PAGE = 20

  before_action :require_business!
  before_action :set_post, only: [ :show, :update_caption, :regenerate, :destroy ]

  def index
    page = [ params.fetch(:page, 1).to_i, 1 ].max
    per_page = [ [ params.fetch(:per_page, PER_PAGE).to_i, 1 ].max, 100 ].min
    scope = current_business.generated_posts
      .with_attached_video
      .with_attached_output_images
      .with_attached_photos
      .includes(media_items: { file_attachment: :blob })
      .recent
    posts = scope.limit(per_page).offset((page - 1) * per_page)

    render json: {
      generated_posts: Mobile::GeneratedPostSerializer.render_collection(posts, url_options: serializer_url_options, include_media: false),
      pagination: {
        page: page,
        per_page: per_page,
        has_more: scope.count > page * per_page
      }
    }
  end

  def create
    result = GeneratedPosts::Creator.call(
      business: current_business,
      attributes: generated_post_params,
      media_item_ids: mobile_media_item_ids
    )

    render_result(result, success_status: :created)
  end

  def quick_create
    result = GeneratedPosts::QuickCreator.call(
      business: current_business,
      platform: params[:platform],
      content_type: params[:content_type] || "slideshow"
    )

    render_result(result, success_status: :created)
  end

  def show
    render json: { generated_post: serialize_post(@post) }
  end

  def update_caption
    GeneratedPosts::CaptionUpdater.call(post: @post, params: caption_params)
    render json: { generated_post: serialize_post(@post.reload) }
  end

  def regenerate
    unless @post.ready?
      render_error("post_not_ready", I18n.t("flash.post_not_ready"), status: :conflict)
      return
    end

    Billing::UsageLimiter.consume!(
      current_business,
      category: :content_action,
      source: "mobile.generated_posts.regenerate",
      reference: @post,
      metadata: { platform: @post.platform, content_type: @post.content_type }
    )
    @post.update!(status: :analyzing, owner_feedback: params[:feedback].presence)
    GeneratePostJob.perform_later(@post.id)
    render json: { generated_post: serialize_post(@post.reload) }
  end

  def destroy
    @post.destroy!
    render json: { status: "deleted", id: @post.id }
  end

  private

  def render_result(result, success_status:)
    if result.success?
      render json: { generated_post: serialize_post(result.post) }, status: success_status
    elsif result.billing_limit_exceeded?
      render_billing_limit_exceeded(result.billing_error)
    else
      render json: {
        error: {
          code: "validation_failed",
          message: result.errors.to_sentence,
          details: { errors: result.errors }
        }
      }, status: :unprocessable_entity
    end
  end

  def serialize_post(post)
    Mobile::GeneratedPostSerializer.render(post, url_options: serializer_url_options)
  end

  def set_post
    @post = current_business.generated_posts.find(params[:id])
  end

  def generated_post_params
    source = params[:generated_post].present? ? params.require(:generated_post) : params
    source.permit(:platform, :title, :content_type, :user_prompt)
  end

  def caption_params
    params.permit(:title, :post_body, :hashtags)
  end

  def mobile_media_item_ids
    nested_ids = params.dig(:generated_post, :media_item_ids)
    Array(nested_ids.presence || params[:media_item_ids] || params["media_item_ids[]"])
  end

  def require_business!
    return if current_business

    render_error("business_required", "Create a business profile before generating posts.", status: :conflict)
  end
end
