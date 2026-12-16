# Append-only log of every AI provider call. Used for cost/latency diagnostics
# and the admin usage dashboard; billing limits use BillingUsageEvent.
# No updated_at — these records are immutable once created.
class AIUsageLog < ApplicationRecord
  belongs_to :business

  validates :caller, presence: true

  scope :today_for, ->(business) {
    zone = ActiveSupport::TimeZone[business.timezone] || Time.zone
    where(business: business).where("created_at >= ?", zone.now.beginning_of_day.utc)
  }

  scope :since, ->(time) { where("created_at >= ?", time) }
end
