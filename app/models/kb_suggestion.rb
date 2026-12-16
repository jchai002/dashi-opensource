# Stores a proposed knowledge base update detected from an owner edit.
# When the owner edits an AI draft before sending, AnalyzeEditJob checks
# if the edit contains a factual correction. If so, it creates a KbSuggestion
# and notifies the owner via SMS. The owner replies YES to apply, or ignores.
class KbSuggestion < ApplicationRecord
  belongs_to :business
  belongs_to :message

  enum :status, { pending: 0, accepted: 1, rejected: 2, expired: 3 }
  enum :suggestion_type, { permanent: 0, temporary: 1 }

  validates :suggested_update, presence: true
  validates :suggestion_type, presence: true

  scope :actionable, -> { where(status: :pending) }
end
