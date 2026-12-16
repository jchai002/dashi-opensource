# Lists, uploads, and deletes media library items for the mobile app.
class Api::Mobile::V1::MediaItemsController < Api::Mobile::V1::BaseController
  PER_PAGE = 30

  before_action :require_business!

  def index
    page = [params.fetch(:page, 1).to_i, 1].max
    per_page = [[params.fetch(:per_page, PER_PAGE).to_i, 1].max, 100].min
    scope = current_business.media_items.recent.with_attached_file
    items = scope.limit(per_page).offset((page - 1) * per_page)

    render json: {
      media_items: Mobile::MediaItemSerializer.render_collection(items, url_options: serializer_url_options),
      pagination: {
        page: page,
        per_page: per_page,
        has_more: scope.count > page * per_page
      }
    }
  end

  def create
    files = Array(params[:files] || params["files[]"]).flatten.reject(&:blank?)

    if files.empty?
      render_error("no_files", "Choose at least one image to upload.", status: :unprocessable_entity)
      return
    end

    result = MediaLibrary::Uploader.call(business: current_business, files: files)
    payload = upload_payload(result)

    unless upload_accepted?(result)
      payload[:error] = {
        code: "upload_failed",
        message: result.errors.to_sentence.presence || "Unable to upload media.",
        details: { errors: result.errors }
      }
    end

    render json: payload, status: upload_status(result)
  end

  def destroy
    item = current_business.media_items.find(params[:id])
    item.destroy!
    render json: { status: "deleted", id: item.id }
  end

  private

  def upload_payload(result)
    {
      media_items: Mobile::MediaItemSerializer.render_collection(result.new_items, url_options: serializer_url_options),
      duplicate_items: Mobile::MediaItemSerializer.render_collection(result.duplicate_items.uniq, url_options: serializer_url_options),
      counts: {
        uploaded: result.new_count,
        duplicates: result.dup_count
      },
      errors: result.errors
    }
  end

  def upload_status(result)
    return :created if result.success?
    return result.new_items.any? ? :created : :ok if upload_accepted?(result)

    :unprocessable_entity
  end

  def upload_accepted?(result)
    result.new_items.any? || result.duplicate_items.any?
  end

  def require_business!
    return if current_business

    render_error("business_required", "Create a business profile before managing media.", status: :conflict)
  end
end
