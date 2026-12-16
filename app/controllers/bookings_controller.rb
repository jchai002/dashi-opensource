# Bookings index page — shows all confirmed bookings grouped by date.
# Bookings are created/cancelled through the AI conversation flow, not here.
class BookingsController < ApplicationController
  before_action :require_auth

  def index
    @business = current_business
    @bookings = @business.bookings.confirmed
                         .where("starts_at >= ?", Time.current.beginning_of_day)
                         .includes(:bookable_resource)
                         .order(:starts_at)
  end
end
