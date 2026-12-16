# Base controller for the Hotwire web app. Handles shared auth, locale,
# OAuth state, and product-wide rescue flows.
class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  # Set locale from ?locale= param, cookie, or default to English.
  around_action :switch_locale

  helper_method :current_user, :logged_in?, :current_business, :admin?, :impersonating?, :admin_impersonating?

  rescue_from ActiveRecord::RecordNotFound do
    redirect_to after_login_path, alert: t("flash.not_found")
  end

  rescue_from Billing::LimitExceeded, with: :handle_billing_limit_exceeded

  private

  def switch_locale(&action)
    locale = params[:locale] || cookies[:locale] || I18n.default_locale
    locale = I18n.default_locale unless I18n.available_locales.map(&:to_s).include?(locale.to_s)
    if params[:locale].present?
      cookies[:locale] = { value: locale, expires: 1.year.from_now }
      # Keep business preferred_language in sync so Turbo broadcasts
      # and notifications use the same locale as the UI.
      current_business&.update_column(:preferred_language, locale.to_s) if current_business&.preferred_language != locale.to_s
    end
    I18n.with_locale(locale, &action)
  end

  # Returns the signed-in User, or nil.
  def current_user
    @current_user ||= User.find_by(id: session[:user_id]) if session[:user_id]
  end

  def logged_in?
    current_user.present?
  end

  def impersonating?
    session[:admin_user_id].present?
  end

  def admin_impersonating?
    return false unless session[:admin_user_id].present?

    User.find_by(id: session[:admin_user_id])&.admin? == true
  end

  # The business owned by the signed-in user.
  def current_business
    current_user&.business
  end

  # Where to send users after login — admins go to admin dashboard,
  # new users go to onboarding/business assistant, returning users go to dashboard.
  def after_login_path
    if current_user&.admin?
      admin_root_path
    elsif current_business && !current_business.contact_info_saved?
      onboarding_path
    elsif current_business && !current_business.onboarding_complete?
      business_assistant_path
    elsif current_business
      business_path(current_business)
    else
      root_path
    end
  end

  # before_action guard — redirects unauthenticated visitors to the login page.
  def require_auth
    unless logged_in?
      redirect_to login_path, alert: t("flash.sign_in_required")
    end
  end

  def admin?
    current_user&.admin?
  end

  # -- OAuth CSRF state helpers -----------------------------------------------
  # Generates a random state token that encodes the business ID, stores it in
  # the session, and returns the token. Used by OAuth redirect actions.
  def generate_oauth_state(business_id)
    token = SecureRandom.urlsafe_base64(32)
    session[:oauth_state] = { token: token, business_id: business_id }
    token
  end

  # Verifies the state token from the OAuth callback matches what we stored.
  # Returns the business_id on success, nil on failure. Clears the session
  # entry to prevent replay.
  def verify_oauth_state(state)
    stored = session.delete(:oauth_state)
    return nil unless stored && ActiveSupport::SecurityUtils.secure_compare(stored["token"].to_s, state.to_s)
    stored["business_id"]
  end

  # Reads the browser timezone from the cookie set on auth pages.
  # Returns the IANA timezone string (e.g. "America/Los_Angeles") or nil.
  # The Business model's normalize_timezone callback converts to Rails format.
  def browser_timezone
    cookies[:browser_timezone].presence
  end

  # before_action guard for admin-only controllers.
  def require_admin
    unless logged_in? && current_user.admin?
      redirect_to root_path, alert: t("flash.not_authorized")
    end
  end

  def handle_billing_limit_exceeded(error)
    respond_to do |format|
      format.json do
        render json: {
          error: {
            code: "billing_limit_exceeded",
            category: error.category,
            message: error.message
          }
        }, status: :payment_required
      end
      format.turbo_stream do
        render turbo_stream: turbo_stream.update(
          "modal_root",
          partial: "billing/limit_modal",
          locals: { business: error.business || current_business, category: error.category }
        )
      end
      format.html do
        redirect_back fallback_location: billing_path,
          flash: { billing_limit_exceeded_category: error.category }
      end
      format.any do
        redirect_back fallback_location: billing_path,
          flash: { billing_limit_exceeded_category: error.category }
      end
    end
  end
end
