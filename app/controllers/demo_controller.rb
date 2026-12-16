# Public demo pages for Meta app review. No login required — auto-signs in
# as the appropriate business owner so reviewers can test flows directly.
#
#   /demo       → Business 1 (Happy Nails) — messaging demo
#   /oauth-demo → Ann Lee Photography — OAuth connect/disconnect/deauth testing
class DemoController < ApplicationController
  include BusinessDashboard

  skip_before_action :require_auth, raise: false

  # GET /demo — messaging flow demo (business 1, already connected)
  def show
    load_demo_business(Business.first)
  end

  # GET /demo/edit — business settings page (for SMS consent review, etc.)
  def edit
    business = Business.first
    session[:user_id] = business.user_id
    redirect_to edit_business_path(business)
  end

  # GET /oauth-demo — OAuth flow demo (Ann Lee Photography, for connect/deauth testing)
  def oauth
    load_demo_business(Business.find_by(name: "Ann Lee Photography") || Business.second)
  end

  # POST /demo/sync_reviews — trigger immediate Google review poll for demo
  def sync_reviews
    business = Business.first
    conn = business.google_connection
    if conn
      PollGoogleReviewsJob.perform_later(conn.id)
      redirect_to demo_path, notice: "Syncing Google reviews..."
    else
      redirect_to demo_path, alert: "No Google connection found."
    end
  end

  # DELETE /demo/reset — wipe demo data, keep platform connections and settings
  def reset
    business = Business.first
    business.update!(knowledge_base: nil, temporary_notes: nil)
    business.bookings.destroy_all
    business.assistant_messages.destroy_all
    business.conversations.destroy_all
    redirect_to demo_path, notice: "Demo business reset."
  end

  private

  def load_demo_business(business)
    @business = business
    session[:user_id] = @business.user_id
    load_dashboard_data
    render "businesses/show"
  end
end
