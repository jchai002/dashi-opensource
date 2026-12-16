# Publishes content to Instagram via the Content Publishing API.
# Uses the Instagram container flow: create media container → wait until ready → publish.
# Carousel posts create and wait on child containers before publishing the parent.
# All IG connections use graph.instagram.com (Instagram Business Login).
module Outbound
  class InstagramPublishAdapter
    include MetaRetryable

    POLL_INTERVAL = 3.seconds
    POLL_TIMEOUT  = 120.seconds

    def publish(adaptation)
      item = adaptation.cross_post
      business = item.business
      @ig_conn = business.instagram_connection
      raise "No Instagram connection found" unless @ig_conn

      @ig_user_id = @ig_conn.platform_asset_id
      @api_host = "https://graph.instagram.com"
      caption = build_caption(adaptation)

      result = case item.post_type
      when "text"  then publish_single_image(caption, item)
      when "image" then publish_image_post(caption, item)
      when "video" then publish_reel(caption, item)
      end

      {
        post_id: result[:id],
        post_url: result[:permalink] || "https://www.instagram.com/p/#{result[:shortcode]}/"
      }
    end

    private

    def build_caption(adaptation)
      parts = []
      parts << adaptation.title if adaptation.title.present?
      parts << adaptation.final_text
      hashtags = Array(adaptation.hashtags).map { |t| "##{t.delete('#')}" }
      parts << hashtags.join(" ") if hashtags.any?
      parts.join("\n\n")
    end

    # Single image post (also used for text-only posts since IG requires media)
    def publish_single_image(caption, item)
      urls = media_urls(item)
      raise "Instagram requires at least one image" if urls.empty?

      container = create_container(image_url: urls.first, caption: caption)
      wait_for_container(container["id"])
      publish_container(container["id"])
    end

    # Single or carousel image post
    def publish_image_post(caption, item)
      urls = media_urls(item)
      raise "Instagram requires at least one image" if urls.empty?

      if urls.size == 1
        publish_single_image(caption, item)
      else
        publish_carousel(caption, urls)
      end
    end

    # Carousel post: create child containers, then carousel container, then publish
    def publish_carousel(caption, urls)
      # Step 1: Create child containers (max 10 per IG rules)
      children_ids = urls.first(10).map do |url|
        child = create_container(image_url: url, is_carousel_item: true)
        wait_for_container(child["id"])
        child["id"]
      end

      # Step 2: Create carousel container
      carousel = create_container(
        media_type: "CAROUSEL",
        caption: caption,
        children: children_ids.join(",")
      )

      # Step 3: Wait for carousel assembly, then publish
      wait_for_container(carousel["id"])
      publish_container(carousel["id"])
    end

    # Reel (video) post
    def publish_reel(caption, item)
      urls = media_urls(item)
      raise "No video attached" if urls.empty?

      # Step 1: Create video container
      container = create_container(
        media_type: "REELS",
        video_url: urls.first,
        caption: caption
      )

      # Step 2: Poll until ready
      wait_for_container(container["id"])

      # Step 3: Publish
      publish_container(container["id"])
    end

    # POST /{ig_user_id}/media — creates a media container
    def create_container(params)
      with_retry("create container") do
        response = api_conn.post("/v22.0/#{@ig_user_id}/media") do |req|
          req.headers["Authorization"] = "Bearer #{@ig_conn.access_token}"
          req.body = params
        end

        handle_response(response, "create container")
      end
    end

    # POST /{ig_user_id}/media_publish — publishes a container
    def publish_container(container_id)
      result = with_retry("publish") do
        response = api_conn.post("/v22.0/#{@ig_user_id}/media_publish") do |req|
          req.headers["Authorization"] = "Bearer #{@ig_conn.access_token}"
          req.body = { creation_id: container_id }
        end

        handle_response(response, "publish")
      end

      # Fetch permalink/shortcode for the post URL
      permalink_resp = api_conn.get("/v22.0/#{result['id']}") do |req|
        req.headers["Authorization"] = "Bearer #{@ig_conn.access_token}"
        req.params = { fields: "id,shortcode,permalink" }
      end
      permalink_data = parse_body(permalink_resp)

      { id: result["id"], shortcode: permalink_data["shortcode"], permalink: permalink_data["permalink"] }
    end

    # Poll container status until FINISHED before publishing.
    def wait_for_container(container_id)
      deadline = Time.current + POLL_TIMEOUT

      loop do
        raise "Instagram media processing timed out" if Time.current > deadline

        response = api_conn.get("/v22.0/#{container_id}") do |req|
          req.headers["Authorization"] = "Bearer #{@ig_conn.access_token}"
          req.params = { fields: "status_code" }
        end

        data = parse_body(response)
        status = data["status_code"]

        case status
        when "FINISHED" then return
        when "ERROR"    then raise "Instagram media processing failed: #{data}"
        else sleep(POLL_INTERVAL)
        end
      end
    end

    def handle_response(response, context)
      check_ig_auth_response(response, @ig_conn, context)
    end

    # Extracts the parsed response body. Faraday's :json middleware handles
    # parsing, but raw responses (e.g. from GET requests without middleware
    # on that specific call) need manual parsing.
    def parse_body(response)
      response.body.is_a?(Hash) ? response.body : JSON.parse(response.body)
    end

    def api_conn
      @api_conn ||= Faraday.new(url: @api_host) do |f|
        f.request :url_encoded
        f.response :json
        f.options.open_timeout = 30
        f.options.timeout = 60
      end
    end

    def media_urls(item)
      return [] unless item.media.attached?
      item.media.map do |attachment|
        Rails.application.routes.url_helpers.rails_blob_url(
          attachment, host: ENV.fetch("APP_HOST") { "http://localhost:3000" }
        )
      end
    end
  end
end
