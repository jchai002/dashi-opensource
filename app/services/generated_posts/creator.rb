# Creates a generated post from an explicit ordered media selection.
module GeneratedPosts
  class Creator
    Result = Struct.new(:post, :errors, :billing_error, keyword_init: true) do
      def success?
        errors.empty? && post.present? && post.persisted?
      end

      def billing_limit_exceeded?
        billing_error.present?
      end
    end

    def self.call(business:, attributes:, media_item_ids:)
      new(business: business, attributes: attributes, media_item_ids: media_item_ids).call
    end

    def initialize(business:, attributes:, media_item_ids:)
      @business = business
      @attributes = normalize_attributes(attributes)
      @media_item_ids = Array(media_item_ids).reject(&:blank?).map(&:to_i).uniq
    end

    def call
      errors = validation_errors
      return Result.new(post: nil, errors: errors) if errors.any?

      post = nil
      ActiveRecord::Base.transaction do
        post = business.generated_posts.create!(attributes)
        ordered_media_items.each_with_index do |media_item, position|
          post.post_media_items.create!(media_item: media_item, position: position)
        end
        Billing::UsageLimiter.consume!(
          business,
          category: :content_action,
          source: "generated_posts.create",
          reference: post,
          metadata: { platform: post.platform, content_type: post.content_type }
        )
        business.media_items.where(id: ordered_media_items.map(&:id)).update_all("times_selected = times_selected + 1")
      end

      GeneratePostJob.perform_later(post.id)
      Result.new(post: post, errors: [])
    rescue Billing::LimitExceeded => e
      Result.new(post: nil, errors: [e.message], billing_error: e)
    rescue ActiveRecord::RecordInvalid => e
      Result.new(post: e.record, errors: e.record.errors.full_messages)
    end

    private

    attr_reader :business, :attributes, :media_item_ids

    def normalize_attributes(raw)
      raw.to_h.symbolize_keys.slice(:platform, :title, :content_type, :user_prompt).tap do |attrs|
        attrs[:content_type] = attrs[:content_type].presence || "slideshow"
      end
    end

    def validation_errors
      errors = []
      errors << I18n.t("generated_posts.errors.photos_required") if media_item_ids.empty? || ordered_media_items.empty?
      errors << I18n.t("flash.invalid_platform") unless GeneratedPost::PLATFORMS.include?(attributes[:platform])
      errors << I18n.t("generated_posts.errors.invalid_content_type", default: "Invalid content type.") unless GeneratedPost.content_types.key?(attributes[:content_type].to_s)
      errors << I18n.t("generated_posts.errors.tiktok_no_photo_post") if attributes[:platform] == "tiktok" && attributes[:content_type].to_s == "photo_post"
      errors
    end

    def ordered_media_items
      @ordered_media_items ||= begin
        by_id = business.media_items.where(id: media_item_ids).index_by(&:id)
        media_item_ids.filter_map { |id| by_id[id] }
      end
    end
  end
end
