# Publishes content to a Facebook Page via the Graph API.
# Supports text, single image, carousel (multi-image), and video/reel posts.
# Uses Koala gem with the Page token from PlatformConnection.
module Outbound
  class FacebookPublishAdapter
    include MetaRetryable

    def publish(adaptation)
      item = adaptation.cross_post
      business = item.business
      fb_conn = business.cross_post_connection("facebook")
      raise "No Facebook connection found" unless fb_conn

      graph = Koala::Facebook::API.new(fb_conn.access_token)
      page_id = fb_conn.platform_asset_id
      text = build_post_text(adaptation)

      result = with_retry("publish") do
        case item.post_type
        when "text"  then publish_text(graph, page_id, text)
        when "image" then publish_images(graph, page_id, text, item)
        when "video" then publish_video(graph, page_id, text, adaptation, item)
        end
      end

      post_id = result["id"] || result["post_id"]
      {
        post_id: post_id,
        post_url: "https://www.facebook.com/#{page_id}/posts/#{post_id&.split('_')&.last}"
      }
    rescue Koala::Facebook::AuthenticationError => e
      fb_conn.revoke!
      Rails.logger.error "[FacebookPublishAdapter] Token revoked for connection #{fb_conn.id}: #{e.message}"
      raise
    end

    private

    def build_post_text(adaptation)
      parts = []
      parts << adaptation.title if adaptation.title.present?
      parts << adaptation.final_text
      hashtags = Array(adaptation.hashtags).map { |t| "##{t.delete('#')}" }
      parts << hashtags.join(" ") if hashtags.any?
      parts.join("\n\n")
    end

    # Text-only post to page feed
    def publish_text(graph, page_id, text)
      graph.put_connections(page_id, "feed", message: text)
    end

    # Single image or carousel post
    def publish_images(graph, page_id, text, item)
      urls = media_urls(item)

      if urls.size == 1
        # Single photo post
        graph.put_connections(page_id, "photos", message: text, url: urls.first)
      else
        # Carousel: upload each as unpublished, then create feed post linking them
        photo_ids = urls.map do |url|
          result = graph.put_connections(page_id, "photos", url: url, published: false)
          result["id"]
        end

        attached = photo_ids.each_with_index.map { |id, i| ["attached_media[#{i}]", "{\"media_fbid\":\"#{id}\"}"] }.to_h
        graph.put_connections(page_id, "feed", { message: text }.merge(attached))
      end
    end

    # Video/Reel post
    def publish_video(graph, page_id, text, adaptation, item)
      url = media_urls(item).first
      raise "No video attached" unless url

      params = {
        file_url: url,
        description: text
      }
      params[:title] = adaptation.title if adaptation.title.present?

      graph.put_connections(page_id, "videos", params)
    end

    # Generate publicly accessible URLs for ActiveStorage attachments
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
