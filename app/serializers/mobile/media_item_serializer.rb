# Serializes reusable business media library items for mobile clients.
module Mobile
  class MediaItemSerializer < BaseSerializer
    def initialize(media_item, url_options: {})
      @media_item = media_item
      @url_options = url_options
    end

    def as_json
      {
        id: media_item.id,
        media_type: media_item.media_type,
        source: media_item.source,
        checksum: media_item.checksum,
        analyzed: media_item.analyzed?,
        analyzed_at: timestamp(media_item.analyzed_at),
        ai_analysis: media_item.ai_analysis || {},
        times_selected: media_item.times_selected,
        times_posted: media_item.times_posted,
        platform_post_counts: media_item.platform_post_counts || {},
        asset: file_asset,
        thumbnail: thumbnail_asset,
        created_at: timestamp(media_item.created_at),
        updated_at: timestamp(media_item.updated_at)
      }
    end

    private

    attr_reader :media_item, :url_options

    def file_asset
      return nil unless media_item.file.attached?

      AssetSerializer.render(media_item.file.attachment, url_options: url_options)
    end

    def thumbnail_asset
      return nil unless media_item.file.attached?

      AssetSerializer.render(media_item.thumbnail, url_options: url_options)
    end
  end
end
