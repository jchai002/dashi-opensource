# Serializes generated posts, selected media, and downloadable/rendered assets.
module Mobile
  class GeneratedPostSerializer < BaseSerializer
    def initialize(generated_post, url_options: {}, include_media: true)
      @generated_post = generated_post
      @url_options = url_options
      @include_media = include_media
    end

    def as_json
      {
        id: generated_post.id,
        platform: generated_post.platform,
        status: generated_post.status,
        content_type: generated_post.content_type,
        source: generated_post.source,
        title: generated_post.title,
        post_body: generated_post.post_body,
        hashtags: generated_post.hashtags || [],
        user_prompt: generated_post.user_prompt,
        owner_feedback: generated_post.owner_feedback,
        aspect_ratio: generated_post.aspect_ratio,
        content_spec: generated_post.content_spec || {},
        photo_analysis: generated_post.photo_analysis || [],
        publishing: generated_post.publishing?,
        publish_error: generated_post.publish_error,
        posted_at: timestamp(generated_post.posted_at),
        render_duration_ms: generated_post.render_duration_ms,
        ai_provider: generated_post.ai_provider,
        ai_cost_cents: generated_post.ai_cost_cents,
        assets: assets,
        media_items: media_items,
        created_at: timestamp(generated_post.created_at),
        updated_at: timestamp(generated_post.updated_at)
      }
    end

    private

    attr_reader :generated_post, :url_options, :include_media

    def assets
      {
        preview_image: preview_image,
        video: serialize_asset(generated_post.video.attachment),
        output_images: generated_post.output_images.attachments.map { |attachment| serialize_asset(attachment) },
        photos: generated_post.photos.attachments.map { |attachment| serialize_asset(attachment) }
      }
    end

    def preview_image
      preview_asset = generated_post.output_images.attachments.first ||
        generated_post.photos.attachments.first ||
        selected_media_preview

      serialize_asset(preview_asset, downloadable: false)
    end

    def selected_media_preview
      media_item = generated_post.media_items.first
      return nil unless media_item&.file&.attached?

      media_item.thumbnail
    end

    def serialize_asset(attachment, downloadable: true)
      return nil unless attachment

      AssetSerializer.render(
        attachment,
        url_options: url_options,
        download_url: downloadable ? asset_download_url(attachment) : nil
      )
    end

    def asset_download_url(attachment)
      return nil if url_options[:host].blank?

      Rails.application.routes.url_helpers.api_mobile_v1_generated_post_asset_url(
        generated_post,
        attachment.blob_id,
        **url_options
      )
    end

    def media_items
      return [] unless include_media

      MediaItemSerializer.render_collection(generated_post.media_items, url_options: url_options)
    end
  end
end
