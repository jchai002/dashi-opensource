# Immutable usage event for plan metering. These records power monthly
# inbox-response and content-action limits separately from raw AI cost logs.
class BillingUsageEvent < ApplicationRecord
  CATEGORIES = %w[
    inbox_response
    content_action
    owner_assistant
    onboarding
    kb_extraction
    admin
  ].freeze

  belongs_to :business
  belongs_to :reference, polymorphic: true, optional: true

  validates :category, presence: true, inclusion: { in: CATEGORIES }
  validates :quantity, numericality: { only_integer: true, greater_than: 0 }
  validates :source, presence: true

  scope :in_period, ->(range) { where(created_at: range) }
end
