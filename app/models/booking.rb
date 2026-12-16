# A time slot on a bookable resource. Created when the AI books on behalf of
# a customer (after approval and before confirmation delivery), or when the owner texts
# a booking command directly to Dashi.
#
# All times stored in UTC. The business's timezone is used for display and
# input parsing. Status tracks the lifecycle: confirmed → completed or cancelled.
class Booking < ApplicationRecord
  include LocalizedBroadcasting

  belongs_to :bookable_resource, optional: true
  belongs_to :business
  belongs_to :conversation, optional: true

  after_commit :broadcast_to_list, on: [:create, :update]

  enum :status, { confirmed: 0, cancelled: 1, completed: 2 }

  validates :starts_at, :ends_at, presence: true
  validate :ends_after_starts
  validate :no_overlapping_bookings

  scope :confirmed, -> { where(status: :confirmed) }
  scope :upcoming, -> { where("starts_at > ?", Time.current) }

  # Returns bookings for a given date in the business's timezone.
  scope :for_date, ->(date, timezone) {
    zone = ActiveSupport::TimeZone[timezone] || Time.zone
    day_start = zone.parse(date.to_s).beginning_of_day.utc
    day_end = zone.parse(date.to_s).end_of_day.utc
    where(starts_at: day_start..day_end)
  }

  scope :for_resource, ->(resource_id) { where(bookable_resource_id: resource_id) }

  private

  # Broadcast a page refresh to the bookings index so the table re-renders.
  # Uses refresh (morph) instead of replace since bookings are in a grouped table.
  def broadcast_to_list
    broadcast_in_locale do
      Turbo::StreamsChannel.broadcast_refresh_to(business, :bookings)
    end
  end

  def ends_after_starts
    return if starts_at.blank? || ends_at.blank?

    errors.add(:ends_at, "must be after start time") unless ends_at > starts_at
  end

  # Prevents double-booking the same resource for overlapping time windows.
  # A nil resource means a "generic" slot — overlaps checked against all
  # generic bookings for the same business.
  def no_overlapping_bookings
    return if starts_at.blank? || ends_at.blank?

    scope = Booking.confirmed.where(business: business)
                   .where("starts_at < ? AND ends_at > ?", ends_at, starts_at)

    # Exclude self on updates so rescheduling doesn't conflict with itself
    scope = scope.where.not(id: id) if persisted?

    scope = if bookable_resource_id.present?
              scope.where(bookable_resource_id: bookable_resource_id)
            else
              scope.where(bookable_resource_id: nil)
            end

    errors.add(:base, "overlaps with an existing booking") if scope.exists?
  end
end
