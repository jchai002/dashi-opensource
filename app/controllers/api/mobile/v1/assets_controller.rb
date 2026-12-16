# Streams generated post assets through an authenticated mobile API endpoint.
# The controller scopes blobs to the owner's business before using Active Storage
# streaming helpers, which avoids loading generated videos fully into Rails memory.
class Api::Mobile::V1::AssetsController < Api::Mobile::V1::BaseController
  include ActiveStorage::Streaming

  before_action :require_business!
  before_action :set_generated_post

  def show
    attachment = asset_attachment
    unless attachment
      render_error("asset_not_found", "The requested generated post asset was not found.", status: :not_found)
      return
    end

    blob = attachment.blob
    response.headers["Accept-Ranges"] = "bytes"

    if request.headers["Range"].present?
      send_blob_byte_range_data(blob, request.headers["Range"], disposition: "attachment")
    else
      response.headers["Content-Length"] = blob.byte_size.to_s
      send_blob_stream(blob, disposition: "attachment")
    end
  end

  private

  def set_generated_post
    @generated_post = current_business.generated_posts.find(params[:generated_post_id])
  end

  def asset_attachment
    blob_id = params[:blob_id].to_i
    output_asset_attachments.find { |attachment| attachment.blob_id == blob_id }
  end

  def output_asset_attachments
    [
      @generated_post.video.attachment,
      *@generated_post.output_images.attachments,
      *@generated_post.photos.attachments
    ].compact
  end

  def require_business!
    return if current_business

    render_error("business_required", "Create a business profile before downloading generated post assets.", status: :conflict)
  end
end
