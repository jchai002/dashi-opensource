# Represents anything a business can schedule: a staff member, table, room,
# station, or lane. Created automatically by SyncBookableResourcesJob when
# the owner mentions bookable entities in the Knowledge Base.
#
# Resources are never hard-deleted — when removed from the KB they're
# marked active: false (voided) so booking history is preserved.
class BookableResource < ApplicationRecord
  belongs_to :business
  has_many :bookings, dependent: :restrict_with_error

  validates :name, presence: true,
                   uniqueness: { scope: :business_id, case_sensitive: false }

  scope :active, -> { where(active: true) }

  # Confirmed bookings in the future — used to warn owner when voiding a resource.
  def future_bookings
    bookings.confirmed.where("starts_at > ?", Time.current)
  end
end
