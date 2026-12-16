# Adds toggles for disabling push notifications and requiring
# owner approval for AI-confirmed bookings.
class AddNotificationsAndBookingApprovalToBusinesses < ActiveRecord::Migration[8.1]
  def change
    add_column :businesses, :notifications_enabled, :boolean, default: true, null: false
    add_column :businesses, :require_booking_approval, :boolean, default: false, null: false
  end
end
