# JSON API endpoints for the Content Bridge Chrome extension.
# Handles content extraction, adaptation, retrieval, and post-status tracking.
#
# Auth: session cookie (browser) OR Bearer token (extension).
# CSRF skipped — extension can't send Rails authenticity tokens.
module Api
  class ContentBridgeController < ApplicationController
    skip_before_action :verify_authenticity_token
    before_action :authenticate!
    before_action :log_legacy_cb_usage
    before_action :set_item, only: [:show, :adapt, :posted]

    # POST /api/cross_posts/parse
    # Legacy alias: POST /api/cb/parse
    # Extension sends structured DOM data → creates item, enqueues ParseContentJob.
    # raw_data contains pre-extracted fields (title, body, hashtags, etc.) from
    # the content script's DOM selectors, plus raw_html as AI fallback.
    def parse
      platform = params[:source_platform].presence || params.require(:platform)
      source_url = params[:source_url]

      # Deduplicate by source_url — Chrome extension may fire duplicate requests
      existing = current_business.cross_posts.find_by(source_url: source_url) if source_url.present?
      if existing
        render json: { id: existing.id, status: existing.status }, status: :ok
        return
      end

      item = current_business.cross_posts.create!(
        source_platform: platform,
        source_url: source_url,
        raw_data: params[:raw_data]&.to_unsafe_h || {}
      )

      ParseContentJob.perform_later(item.id)

      render json: { id: item.id, status: item.status }, status: :created
    end

    # POST /api/cross_posts/adapt
    # Legacy alias: POST /api/cb/adapt
    # User requests adaptation for a target platform.
    def adapt
      target = params.require(:target_platform)

      Billing::UsageLimiter.consume!(
        current_business,
        category: :content_action,
        source: "api.content_bridge.adapt",
        reference: @item,
        metadata: { target_platform: target }
      )
      AdaptContentJob.perform_later(@item.id, target)

      render json: { id: @item.id, target_platform: target, status: "enqueued" }
    end

    # GET /api/cross_posts/content/:id
    # Legacy alias: GET /api/cb/content/:id
    # Returns full item with all adaptations.
    def show
      render json: {
        id: @item.id,
        source_platform: @item.source_platform,
        source_url: @item.source_url,
        status: @item.status,
        parsed_content: @item.parsed_content,
        media_paths: @item.media_paths,
        created_at: @item.created_at,
        adaptations: @item.content_adaptations.map { |a|
          {
            id: a.id,
            target_platform: a.target_platform,
            post_body: a.post_body,
            hashtags: a.hashtags,
            owner_edited_text: a.owner_edited_text,
            status: a.status,
            posted_at: a.posted_at
          }
        }
      }
    end

    # POST /api/cross_posts/posted
    # Legacy alias: POST /api/cb/posted
    # Extension reports that content was posted on a target platform.
    def posted
      adaptation = if params[:adaptation_id].present?
        @item.content_adaptations.find(params[:adaptation_id])
      else
        @item.content_adaptations.find_by!(target_platform: params.require(:target_platform))
      end
      adaptation.mark_posted!(method: "browser")

      render json: { id: adaptation.id, status: adaptation.status, posted_at: adaptation.posted_at }
    end

    private

    def authenticate!
      return if current_user&.business

      render json: { error: "Unauthorized" }, status: :unauthorized
    end

    def log_legacy_cb_usage
      return unless request.path.start_with?("/api/cb")

      Rails.logger.info("[ChromeExtension] Legacy /api/cb endpoint used: #{request.method} #{request.path}")
    end

    def set_item
      @item = current_business.cross_posts.find(params[:id])
    rescue ActiveRecord::RecordNotFound
      render json: { error: "Not found" }, status: :not_found
    end
  end
end
