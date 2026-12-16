# Join model linking a GeneratedPost to a MediaItem from the media library.
# Position field controls the display/slide order. This replaces direct
# ActiveStorage photo attachments, enabling photo reuse across posts.
class PostMediaItem < ApplicationRecord
  belongs_to :generated_post
  belongs_to :media_item

  validates :generated_post_id, uniqueness: { scope: :media_item_id }
end
