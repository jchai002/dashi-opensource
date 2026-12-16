# AI-generated content post for a specific platform. Supports multiple content
# types: photo posts (text overlay on images), slideshow videos (Remotion), and
# AI videos (revid.ai). Tracks the full lifecycle from analysis through posting.
#
# Photos come from the media library via post_media_items join records,
# enabling reuse across multiple posts without re-uploading.
class GeneratedPost < ApplicationRecord
  include LocalizedBroadcasting

  belongs_to :business
  belongs_to :music_track, optional: true
  has_many :post_media_items, -> { order(:position) }, dependent: :destroy
  has_many :media_items, through: :post_media_items
  has_many_attached :photos          # legacy direct uploads (Phase 3 migrates to media_items)
  has_one_attached :video            # slideshow + ai_video output
  has_many_attached :output_images   # photo_post output

  enum :status, {
    analyzing: 0,
    planning: 1,
    rendering: 2,
    ready: 3,
    posted: 4,
    failed: 5
  }

  enum :content_type, { photo_post: 0, slideshow: 1, ai_video: 2 }
  enum :source, { manual: 0, scheduled: 1 }, prefix: true

  PLATFORMS = %w[facebook instagram tiktok xiaohongshu].freeze

  validates :platform, presence: true, inclusion: { in: PLATFORMS }

  scope :recent, -> { order(created_at: :desc) }

  # Push live updates to the generated posts index page and show page
  after_commit :broadcast_to_list, on: [:create, :update]
  after_commit :broadcast_to_show, on: :update

  # Total AI cost across analysis + planning steps
  def total_ai_cost_cents
    ai_cost_cents || 0
  end

  # The final post body text (AI-generated, possibly owner-edited)
  def display_post_body
    post_body.presence || "No caption generated yet."
  end

  # Number of slides in the planned composition
  def slide_count
    content_spec.dig("slides")&.length || 0
  end

  # Estimated video duration from the spec
  def estimated_duration_sec
    return 0 unless content_spec["slides"].present?

    content_spec["slides"].sum { |s| s["duration_sec"] || 3 }
  end

  # The final text for posting (matches content_adaptation interface)
  def final_text
    post_body
  end

  def mark_posted!(method: "browser")
    update!(
      status: :posted,
      posted_at: posted_at || Time.current,
      publish_method: publish_method.presence || method,
      publishing: false,
      publish_error: nil
    )
  end

  private

  def broadcast_to_list
    broadcast_in_locale do
      if previously_new_record?
        Turbo::StreamsChannel.broadcast_prepend_to(
          [business, :generated_posts],
          target: "generated_posts",
          partial: "generated_posts/item_card",
          locals: { item: self }
        )
        Turbo::StreamsChannel.broadcast_remove_to(
          [business, :generated_posts],
          target: "generated_posts_empty"
        )
      else
        Turbo::StreamsChannel.broadcast_replace_to(
          [business, :generated_posts],
          target: ActionView::RecordIdentifier.dom_id(self),
          partial: "generated_posts/item_card",
          locals: { item: self }
        )
      end
    end
  end

  # Live-update the show page when status, publishing, or publish_error changes.
  # In-progress states (small spinner HTML) use broadcast_replace for instant swap.
  # Heavy states (ready/posted/failed — with video, forms, share card) use
  # broadcast_refresh which sends a tiny signal and lets Turbo morph the page,
  # avoiding massive HTML payloads over the WebSocket that can fail to render.
  def broadcast_to_show
    return unless saved_change_to_publishing? || saved_change_to_status? || saved_change_to_publish_error?

    broadcast_in_locale do
      if status.in?(%w[analyzing planning rendering])
        Turbo::StreamsChannel.broadcast_replace_to(
          self,
          target: ActionView::RecordIdentifier.dom_id(self, :show_content),
          partial: "generated_posts/show_content",
          locals: { item: self }
        )
      else
        Turbo::StreamsChannel.broadcast_refresh_to(self)
      end
    end
  end
end
