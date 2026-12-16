# JSON API used by the Chrome extension to mark AI-generated posts as posted
# after browser-assisted publishing completes.
module Api
  class GeneratedPostsController < ApplicationController
    skip_before_action :verify_authenticity_token
    before_action :authenticate!
    before_action :set_post

    # POST /api/generated_posts/:id/posted
    def posted
      @post.mark_posted!(method: "browser")

      render json: { id: @post.id, status: @post.status, posted_at: @post.posted_at }
    end

    private

    def authenticate!
      return if current_user&.business

      render json: { error: "Unauthorized" }, status: :unauthorized
    end

    def set_post
      @post = current_business.generated_posts.find(params[:id])
    rescue ActiveRecord::RecordNotFound
      render json: { error: "Not found" }, status: :not_found
    end
  end
end
