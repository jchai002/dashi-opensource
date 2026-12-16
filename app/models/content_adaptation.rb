# An AI-translated adaptation of a CrossPost for a specific Western
# platform (Facebook, Instagram, TikTok). The owner can review and edit the
# post body before posting via the Chrome extension.
#
# Key fields:
#   post_body         — AI-generated translated/reformatted post text
#   hashtags          — platform-appropriate hashtags (jsonb array)
#   owner_edited_text — owner's manual edits (nil = accepted AI draft as-is)
#   status            — pending → adapting → ready → posted → failed
class ContentAdaptation < ApplicationRecord
  include LocalizedBroadcasting

  belongs_to :cross_post
  has_one :business, through: :cross_post

  enum :status, {
    pending: 0,
    adapting: 1,
    ready: 2,
    posted: 3,
    failed: 4
  }

  validates :target_platform, presence: true,
    inclusion: { in: %w[facebook instagram tiktok], message: "%{value} is not a supported platform" }
  validates :target_platform, uniqueness: { scope: :cross_post_id }

  # Push live card updates to the cross post show page when status changes.
  after_commit :broadcast_card_update, on: :update

  # Returns the text the owner approved — their edit if they made one, otherwise the AI draft.
  def final_text
    owner_edited_text.presence || post_body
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

  def broadcast_card_update
    item = cross_post

    broadcast_in_locale do
      # Update the adaptation card on the show page
      Turbo::StreamsChannel.broadcast_replace_to(
        [item, :adaptations],
        target: ActionView::RecordIdentifier.dom_id(self),
        partial: "cross_posts/adaptation_card",
        locals: { adaptation: self, item: item }
      )

      # Update the item card on the index page (platform badges reflect new status)
      Turbo::StreamsChannel.broadcast_replace_to(
        [item.business, :cross_posts],
        target: ActionView::RecordIdentifier.dom_id(item),
        partial: "cross_posts/item_card",
        locals: { item: item }
      )
    end
  end
end
