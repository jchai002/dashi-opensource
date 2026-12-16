# Creates a generated post by auto-selecting suitable media from the library.
module GeneratedPosts
  class QuickCreator
    Result = Struct.new(:post, :errors, :billing_error, keyword_init: true) do
      def success?
        errors.empty? && post.present? && post.persisted?
      end

      def billing_limit_exceeded?
        billing_error.present?
      end
    end

    RECENT_SIMILAR_WINDOW = 30.days

    def self.call(business:, platform:, content_type: "slideshow")
      new(business: business, platform: platform, content_type: content_type).call
    end

    def initialize(business:, platform:, content_type: "slideshow")
      @business = business
      @platform = platform
      @content_type = content_type.presence || "slideshow"
    end

    def call
      errors = validation_errors
      return Result.new(post: nil, errors: errors) if errors.any?

      media_items = selected_media_items
      return Result.new(post: nil, errors: [I18n.t("generated_posts.errors.no_media")]) if media_items.empty?

      post = nil
      ActiveRecord::Base.transaction do
        post = business.generated_posts.create!(platform: platform, content_type: content_type, status: :analyzing)
        media_items.each_with_index do |media_item, position|
          post.post_media_items.create!(media_item: media_item, position: position)
        end
        Billing::UsageLimiter.consume!(
          business,
          category: :content_action,
          source: "generated_posts.quick_create",
          reference: post,
          metadata: { platform: post.platform, content_type: post.content_type }
        )
        business.media_items.where(id: media_items.map(&:id)).update_all("times_selected = times_selected + 1")
      end

      GeneratePostJob.perform_later(post.id)
      Result.new(post: post, errors: [])
    rescue Billing::LimitExceeded => e
      Result.new(post: nil, errors: [e.message], billing_error: e)
    end

    private

    attr_reader :business, :platform, :content_type

    def validation_errors
      errors = []
      errors << I18n.t("flash.invalid_platform") unless GeneratedPost::PLATFORMS.include?(platform)
      errors << I18n.t("generated_posts.errors.invalid_content_type", default: "Invalid content type.") unless GeneratedPost.content_types.key?(content_type.to_s)
      errors << I18n.t("generated_posts.errors.tiktok_no_photo_post") if platform == "tiktok" && content_type.to_s == "photo_post"
      errors
    end

    def selected_media_items
      limit = content_type.to_s == "photo_post" ? 6 : 8
      base_scope = business.media_items.least_used.with_attached_file
      recent_ids = recent_media_item_ids

      selected = random_low_use_sample(base_scope.where.not(id: recent_ids), limit)
      if selected.length < limit
        selected += random_low_use_sample(
          base_scope.where.not(id: selected.map(&:id)),
          limit - selected.length
        )
      end

      selected
    end

    def random_low_use_sample(scope, limit)
      scope.limit(limit * 4).to_a.sample(limit)
    end

    def recent_media_item_ids
      business.generated_posts
        .where(platform: platform)
        .where(content_type: content_type)
        .where.not(status: GeneratedPost.statuses[:failed])
        .where(created_at: RECENT_SIMILAR_WINDOW.ago..)
        .joins(:post_media_items)
        .distinct
        .pluck("post_media_items.media_item_id")
    end
  end
end
