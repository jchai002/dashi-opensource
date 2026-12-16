# Shared base for OAuth callback controllers. Provides state validation
# and business ownership checks used by all OAuth flows (Meta, Instagram, Google).
module Oauth
  class BaseController < ApplicationController
    before_action :require_auth

    private

    # Verifies the OAuth state token and checks business ownership.
    # Sets @oauth_business on success. Redirects and returns false on failure.
    def verify_callback_state
      business_id = verify_oauth_state(params[:state])
      unless business_id
        redirect_to root_path, alert: t("flash.access_denied")
        return false
      end

      business = Business.find(business_id)
      unless business.user_id == current_user.id
        redirect_to root_path, alert: t("flash.access_denied")
        return false
      end

      @oauth_business = business
      true
    end
  end
end
