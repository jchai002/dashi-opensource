# Manages the business's media library — photo uploads, gallery browsing, and
# deletion. Photos uploaded here are available for selection when creating
# generated posts. Supports bulk upload with automatic dedup via checksum.
# Responds to both HTML (full-page gallery) and JSON (AJAX from post form).
class MediaItemsController < ApplicationController
  PER_PAGE = 10

  before_action :require_auth

  def index
    scope = current_business.media_items.recent.with_attached_file

    # Support explicit offset (used by media picker where initial page size
    # differs from PER_PAGE) or fall back to page-based pagination.
    if params[:offset].present?
      offset = [params[:offset].to_i, 0].max
      @items = scope.limit(PER_PAGE).offset(offset)
      @has_more = scope.count > offset + PER_PAGE
    else
      page = [params.fetch(:page, 1).to_i, 1].max
      @items = scope.limit(PER_PAGE).offset((page - 1) * PER_PAGE)
      @has_more = scope.count > page * PER_PAGE
    end

    # Infinite scroll: return just the item cards for subsequent pages
    if params[:partial].present?
      partial = params[:picker].present? ? "media_items/picker_card" : "media_items/item_card"
      return render partial: partial, collection: @items, as: :item, layout: false
    end
  end

  # Accepts one or more files via AJAX. For each file, computes the checksum
  # and skips duplicates that already exist in this business's library.
  # Returns JSON with rendered card HTML, item data, and dedup counts so the
  # Stimulus controller can update the grid and show toasts without a reload.
  def create
    files = Array(params[:files] || params["files[]"]).flatten.reject(&:blank?)

    if files.empty?
      return render json: { error: t("media_items.flash.no_files") }, status: :unprocessable_entity
    end

    result = MediaLibrary::Uploader.call(business: current_business, files: files)
    render json: json_for(result), status: result.success? ? :ok : :unprocessable_entity
  end

  def destroy
    item = current_business.media_items.find(params[:id])
    item.destroy
    redirect_to media_items_path, notice: t("media_items.flash.deleted")
  end

  # Deletes multiple media items at once. Expects ids[] param.
  def bulk_destroy
    ids = Array(params[:ids]).reject(&:blank?)
    if ids.empty?
      redirect_to media_items_path, alert: t("media_items.flash.no_selection")
      return
    end

    count = current_business.media_items.where(id: ids).destroy_all.size
    redirect_to media_items_path, notice: t("media_items.flash.bulk_deleted", count: count)
  end

  private

  # Build JSON payload for AJAX uploads. Includes rendered card HTML so the
  # JS can insert cards identical to the server-rendered ones (with select
  # targets, delete buttons, i18n, etc.) without duplicating the template.
  def json_for(result)
    new_items = result.new_items.select(&:persisted?)
    {
      cards_html: render_to_string(
        partial: "media_items/item_card",
        collection: new_items,
        as: :item,
        formats: [:html]
      ),
      items: new_items.map { |item|
        { id: item.id, thumbnail_url: url_for(item.thumbnail) }
      },
      new_count: result.new_count,
      dup_count: result.dup_count,
      errors: result.errors
    }
  end
end
