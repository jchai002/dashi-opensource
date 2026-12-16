# A thread between one customer and one business on a single platform.
# For DMs (Facebook/Instagram), platform_conversation_id is the customer's
# platform user ID. For Google reviews, it's the review ID (one review = one conversation).
# For comments, it's the comment ID (one comment = one conversation, like reviews).
class Conversation < ApplicationRecord
  belongs_to :business
  has_many :messages, dependent: :destroy

  enum :status, { active: 0, archived: 1 }
  enum :conversation_type, { direct_message: 0, comment: 1 }

  validates :platform, presence: true
  # Scoped uniqueness: same customer can message on Facebook AND Instagram
  # but only has one conversation per platform.
  validates :platform_conversation_id, presence: true,
    uniqueness: { scope: [:business_id, :platform] }
end
