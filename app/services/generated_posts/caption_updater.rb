# Updates owner-editable generated post copy fields from web or mobile input.
module GeneratedPosts
  class CaptionUpdater
    def self.call(post:, params:)
      new(post: post, params: params).call
    end

    def initialize(post:, params:)
      @post = post
      @params = params
    end

    def call
      post.update!(attributes)
      post
    end

    private

    attr_reader :post, :params

    def attributes
      attrs = {}
      attrs[:title] = params[:title] if params.key?(:title)
      attrs[:post_body] = params[:post_body] if params.key?(:post_body)
      attrs[:hashtags] = parse_hashtags(params[:hashtags]) if params.key?(:hashtags)
      attrs
    end

    def parse_hashtags(raw)
      return [] if raw.blank?

      raw.split(/[,\s]+/).map { |tag| tag.gsub(/^#/, "").strip }.reject(&:blank?)
    end
  end
end
