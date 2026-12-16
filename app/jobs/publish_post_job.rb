# Publishes a GeneratedPost to the target platform via API (Facebook/Instagram).
# Handles video (slideshow) and image (photo_post) content types.
# Modeled after PublishContentJob but operates on GeneratedPost instead of
# ContentAdaptation.
class PublishPostJob < ApplicationJob
  queue_as :default

  IG_POLL_INTERVAL = 3.seconds
  IG_POLL_TIMEOUT = 120.seconds

  def perform(post_id)
    post = GeneratedPost.find(post_id)
    return if post.posted?
    return unless post.publishing? || post.ready?

    # Ensure publishing flag is set (controller sets it, but guard for direct job invocation)
    post.update!(publishing: true, publish_error: nil) unless post.publishing?

    business = post.business
    platform = post.platform
    conn = business.cross_post_connection(platform)
    raise "No #{platform} connection found" unless conn&.oauth?

    text = build_post_text(post)

    result = case platform
    when "facebook" then publish_to_facebook(conn, text, post)
    when "instagram" then publish_to_instagram(conn, text, post)
    else raise ArgumentError, "Unsupported platform: #{platform}"
    end

    post.update!(
      status: :posted,
      posted_at: Time.current,
      platform_post_id: result[:post_id],
      post_url: result[:post_url],
      publish_method: "api",
      publishing: false
    )
  rescue => e
    post&.update!(publish_error: e.message, publishing: false)
    Rails.logger.error "[PublishPostJob] Failed for post #{post_id}: #{e.message}"
  end

  private

  def build_post_text(post)
    parts = []
    parts << post.title if post.title.present?
    parts << post.post_body if post.post_body.present?
    hashtags = Array(post.hashtags).map { |t| "##{t.delete('#')}" }
    parts << hashtags.join(" ") if hashtags.any?
    parts.join("\n\n")
  end

  # --- Facebook publishing via Koala ---

  def publish_to_facebook(conn, text, post)
    graph = Koala::Facebook::API.new(conn.access_token)
    page_id = conn.platform_asset_id

    result = if post.video.attached?
               publish_fb_video(graph, page_id, text, post)
    elsif post.output_images.attached?
               publish_fb_images(graph, page_id, text, post)
    else
               graph.put_connections(page_id, "feed", message: text)
    end

    post_id = result["id"] || result["post_id"]
    {
      post_id: post_id,
      post_url: "https://www.facebook.com/#{page_id}/posts/#{post_id&.split('_')&.last}"
    }
  end

  def publish_fb_video(graph, page_id, text, post)
    url = blob_url(post.video)
    graph.put_connections(page_id, "videos", {
      file_url: url,
      description: text,
      title: post.title.presence
    }.compact)
  end

  def publish_fb_images(graph, page_id, text, post)
    urls = post.output_images.map { |img| blob_url(img) }

    if urls.size == 1
      graph.put_connections(page_id, "photos", message: text, url: urls.first)
    else
      photo_ids = urls.map do |url|
        result = graph.put_connections(page_id, "photos", url: url, published: false)
        result["id"]
      end
      attached = photo_ids.each_with_index.map { |id, i| [ "attached_media[#{i}]", "{\"media_fbid\":\"#{id}\"}" ] }.to_h
      graph.put_connections(page_id, "feed", { message: text }.merge(attached))
    end
  end

  # --- Instagram publishing via Content Publishing API ---

  def publish_to_instagram(conn, text, post)
    @ig_conn = conn
    @ig_user_id = conn.platform_asset_id
    @api_host = "https://graph.instagram.com"

    result = if post.video.attached?
               publish_ig_reel(text, post)
    elsif post.output_images.attached?
               publish_ig_images(text, post)
    else
               raise "No media attached for Instagram publishing"
    end

    {
      post_id: result[:id],
      post_url: result[:permalink] || "https://www.instagram.com/p/#{result[:shortcode]}/"
    }
  end

  def publish_ig_reel(text, post)
    url = blob_url(post.video)
    container = ig_create_container(media_type: "REELS", video_url: url, caption: text)
    ig_wait_for_container(container["id"])
    ig_publish_container(container["id"])
  end

  def publish_ig_images(text, post)
    urls = post.output_images.map { |img| blob_url(img) }

    if urls.size == 1
      container = ig_create_container(image_url: urls.first, caption: text)
      ig_wait_for_container(container["id"])
      ig_publish_container(container["id"])
    else
      children_ids = urls.first(10).map do |url|
        child = ig_create_container(image_url: url, is_carousel_item: true)
        ig_wait_for_container(child["id"])
        child["id"]
      end
      carousel = ig_create_container(media_type: "CAROUSEL", caption: text, children: children_ids.join(","))
      ig_wait_for_container(carousel["id"])
      ig_publish_container(carousel["id"])
    end
  end

  def ig_create_container(params)
    response = ig_api.post("/v22.0/#{@ig_user_id}/media") do |req|
      req.headers["Authorization"] = "Bearer #{@ig_conn.access_token}"
      req.body = params
    end
    ig_handle_response(response)
  end

  def ig_publish_container(container_id)
    response = ig_api.post("/v22.0/#{@ig_user_id}/media_publish") do |req|
      req.headers["Authorization"] = "Bearer #{@ig_conn.access_token}"
      req.body = { creation_id: container_id }
    end
    result = ig_handle_response(response)

    # Fetch permalink
    permalink_resp = ig_api.get("/v22.0/#{result['id']}") do |req|
      req.headers["Authorization"] = "Bearer #{@ig_conn.access_token}"
      req.params = { fields: "id,shortcode,permalink" }
    end
    data = ig_parse(permalink_resp)
    { id: result["id"], shortcode: data["shortcode"], permalink: data["permalink"] }
  end

  def ig_wait_for_container(container_id)
    deadline = Time.current + IG_POLL_TIMEOUT
    loop do
      raise "Instagram media processing timed out" if Time.current > deadline
      response = ig_api.get("/v22.0/#{container_id}") do |req|
        req.headers["Authorization"] = "Bearer #{@ig_conn.access_token}"
        req.params = { fields: "status_code" }
      end
      status = ig_parse(response)["status_code"]
      case status
      when "FINISHED" then return
      when "ERROR"    then raise "Instagram media processing failed"
      else sleep(IG_POLL_INTERVAL)
      end
    end
  end

  def ig_handle_response(response)
    body = ig_parse(response)
    raise "Instagram API error (#{response.status}): #{body}" unless response.success?
    body
  end

  def ig_parse(response)
    response.body.is_a?(Hash) ? response.body : (JSON.parse(response.body) rescue {})
  end

  def ig_api
    @ig_api ||= Faraday.new(url: @api_host) do |f|
      f.request :url_encoded
      f.response :json
    end
  end

  # Generate publicly accessible URL for an ActiveStorage attachment
  def blob_url(attachment)
    Rails.application.routes.url_helpers.rails_blob_url(
      attachment, host: ENV.fetch("APP_HOST") { "http://localhost:3000" }
    )
  end
end
