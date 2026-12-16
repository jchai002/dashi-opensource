# A piece of content extracted from a Chinese social platform (RED/Xiaohongshu,
# Douyin) via the Cross Post Chrome extension. Tracks the lifecycle from
# raw DOM extraction through AI parsing to adaptation for Western platforms.
#
# Key fields:
#   raw_data       — jsonb payload from the Chrome extension (text, img_urls, video_urls, meta_tags)
#   parsed_content — AI-structured output (title, body, hashtags, author, media_urls)
#   media_paths    — ActiveStorage blob references for downloaded images/video
#   status         — pending → parsing → parsed → failed
#   post_type      — text | image | video (inferred from source content during parsing)
class CrossPost < ApplicationRecord
  include LocalizedBroadcasting

  belongs_to :business
  has_many :content_adaptations, dependent: :destroy
  has_many_attached :media

  enum :status, {
    pending: 0,
    parsing: 1,
    parsed: 2,
    failed: 3
  }

  enum :post_type, {
    text: 0,
    image: 1,
    video: 2
  }

  validates :source_platform, presence: true,
    inclusion: { in: %w[xiaohongshu douyin], message: "%{value} is not a supported platform" }

  scope :recent, -> { order(created_at: :desc) }
  scope :for_platform, ->(platform) { where(source_platform: platform) }

  # Push live updates to the cross posts index page
  after_commit :broadcast_to_list, on: [:create, :update]

  private

  def broadcast_to_list
    broadcast_in_locale do
      if previously_new_record?
        Turbo::StreamsChannel.broadcast_prepend_to(
          [business, :cross_posts],
          target: "cross_posts",
          partial: "cross_posts/item_card",
          locals: { item: self }
        )
        Turbo::StreamsChannel.broadcast_remove_to(
          [business, :cross_posts],
          target: "cross_posts_empty"
        )
      else
        Turbo::StreamsChannel.broadcast_replace_to(
          [business, :cross_posts],
          target: ActionView::RecordIdentifier.dom_id(self),
          partial: "cross_posts/item_card",
          locals: { item: self }
        )
      end
    end
  end
end
