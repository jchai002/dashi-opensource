# Serializes Active Storage files and variants into mobile-consumable asset JSON.
module Mobile
  class AssetSerializer < BaseSerializer
    include Rails.application.routes.url_helpers

    def initialize(asset, url_options: {}, download_url: nil)
      @asset = asset
      @route_options = url_options
      @download_url = download_url
    end

    def url_options
      route_options
    end

    def as_json
      return nil unless blob

      {
        id: blob.id,
        filename: blob.filename.to_s,
        content_type: blob.content_type,
        byte_size: blob.byte_size,
        checksum: blob.checksum,
        kind: asset_kind,
        url: asset_url,
        download_url: download_url,
        created_at: timestamp(blob.created_at)
      }
    end

    private

    attr_reader :asset, :route_options, :download_url

    def blob
      @blob ||= if asset.respond_to?(:blob)
        asset.blob
      elsif asset.respond_to?(:attachment) && asset.attachment
        asset.attachment.blob
      end
    end

    def asset_url
      return nil if route_options[:host].blank?

      if representation_asset?
        rails_representation_url(asset, **route_options)
      else
        rails_blob_url(blob, **route_options)
      end
    end

    def representation_asset?
      asset.respond_to?(:variation)
    end

    def asset_kind
      blob.content_type.to_s.start_with?("video/") ? "video" : "image"
    end
  end
end
