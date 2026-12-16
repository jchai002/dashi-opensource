# Handles the OAuth 2.0 flow for connecting a Google Business Profile.
# 1. redirect: sends the business owner to Google's consent screen
# 2. callback: exchanges the authorization code for access + refresh tokens
#    then auto-discovers the account ID and location ID via Google APIs.
# Creates a PlatformConnection with credentials stored in encrypted JSON.
module Oauth
  class GoogleController < Oauth::BaseController

    GOOGLE_AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
    GOOGLE_TOKEN_URL = "https://oauth2.googleapis.com/token"
    SCOPE = "https://www.googleapis.com/auth/business.manage"

    # GET /oauth/google — redirect owner to Google consent screen
    def redirect
      business = current_business
      state = generate_oauth_state(business.id)
      auth_params = {
        client_id: google_client_id,
        redirect_uri: oauth_google_callback_url,
        response_type: "code",
        scope: SCOPE,
        access_type: "offline",
        prompt: "consent",
        state: state
      }

      redirect_to "#{GOOGLE_AUTH_URL}?#{auth_params.to_query}", allow_other_host: true
    end

    # GET /oauth/google/callback — exchange code for tokens.
    # If multiple locations found, stores tokens in session and renders a picker.
    # If single location, connects immediately.
    def callback
      return unless verify_callback_state
      business = @oauth_business

      response = Faraday.post(GOOGLE_TOKEN_URL) do |req|
        req.body = {
          code: params[:code],
          client_id: google_client_id,
          client_secret: google_client_secret,
          redirect_uri: oauth_google_callback_url,
          grant_type: "authorization_code"
        }
      end

      unless response.success?
        Rails.logger.error "[Google OAuth] Token exchange failed: #{response.body}"
        redirect_to business_path(business), alert: t("flash.google_connect_failed")
        return
      end

      data = JSON.parse(response.body)
      all_locations = resolve_all_locations(data["access_token"])

      unless all_locations
        redirect_to business_path(business), alert: t("flash.google_no_locations")
        return
      end

      # Multiple locations — let owner pick
      if all_locations[:locations].size > 1
        session[:google_oauth_tokens] = { "access_token" => data["access_token"], "refresh_token" => data["refresh_token"] }
        session[:google_oauth_account_id] = all_locations[:account_id]
        session[:google_oauth_business_id] = business.id
        @locations = all_locations[:locations]
        @business = business
        render :select_location, layout: "auth"
        return
      end

      # Single location — connect directly
      location = all_locations[:locations].first
      connect_google_location(business, location, all_locations[:account_id], data["access_token"], data["refresh_token"])
      redirect_to business_path(business), notice: t("flash.google_connected")
    end

    # POST /oauth/google/select_location — handles the location picker form
    def select_location
      business = Business.find(session[:google_oauth_business_id])

      # Verify the business belongs to the current user
      unless business.user_id == current_user.id
        redirect_to root_path, alert: t("flash.access_denied")
        return
      end

      tokens = session[:google_oauth_tokens]
      account_id = session[:google_oauth_account_id]

      unless tokens && account_id
        redirect_to business_path(business), alert: t("flash.google_session_expired")
        return
      end

      # Re-fetch the selected location details
      selected_id = params[:location_id]
      all_locations = resolve_all_locations(tokens["access_token"])
      location = all_locations[:locations].find { |l| l["name"] == selected_id }

      unless location
        redirect_to business_path(business), alert: t("flash.google_location_not_found")
        return
      end

      connect_google_location(business, location, account_id, tokens["access_token"], tokens["refresh_token"])

      # Clean up session
      session.delete(:google_oauth_tokens)
      session.delete(:google_oauth_account_id)
      session.delete(:google_oauth_business_id)

      redirect_to business_path(business), notice: t("flash.google_connected")
    end

    # DELETE /oauth/google — disconnect Google Business Profile
    def destroy
      business = current_business
      conns = business.platform_connections.where(platform: "google")
      count = conns.destroy_all.size
      redirect_to business_path(business), notice: t("flash.google_disconnected", count: count)
    end

    private

    # Connects a single Google location: creates/updates the PlatformConnection,
    # injects KB if empty, and queues review import.
    def connect_google_location(business, location, account_id, access_token, refresh_token)
      google_conn = PlatformConnection.find_or_initialize_by(
        platform: "google",
        platform_asset_id: location["name"]
      )

      google_conn.transfer_conversations_to!(business)
      google_conn.business = business
      google_conn.connection_type = "oauth"
      google_conn.credentials = {
        "access_token" => access_token,
        "refresh_token" => refresh_token,
        "account_id" => account_id,
        "title" => location["title"],
        "address" => location.dig("storefrontAddress", "addressLines")&.join(", "),
        "city" => location.dig("storefrontAddress", "locality"),
        "state" => location.dig("storefrontAddress", "administrativeArea"),
        "postal_code" => location.dig("storefrontAddress", "postalCode"),
        "phone" => location.dig("phoneNumbers", "primaryPhone"),
        "website" => location["websiteUri"],
        "category" => location.dig("categories", "primaryCategory", "displayName"),
        "description" => location.dig("profile", "description"),
        "hours" => location["regularHours"]
      }
      google_conn.status = "active"
      google_conn.save!

      GoogleKnowledgeBaseMerger.new(business, location).call
      PollGoogleReviewsJob.perform_later(google_conn.id)
    end

    # Calls Google APIs to find the account and all locations.
    # Returns { account_id: "accounts/123", locations: [...] } or nil.
    def resolve_all_locations(access_token)
      conn = Faraday.new do |f|
        f.request :json
        f.response :json
      end

      # Get accounts
      accounts_response = conn.get("https://mybusinessaccountmanagement.googleapis.com/v1/accounts") do |req|
        req.headers["Authorization"] = "Bearer #{access_token}"
      end

      Rails.logger.info "[Google OAuth] /accounts status=#{accounts_response.status} body=#{accounts_response.body.inspect}"
      return nil unless accounts_response.success?

      accounts = accounts_response.body["accounts"]
      return nil if accounts.blank?

      account = accounts.first
      account_id = account["name"]

      # Get locations with full business details
      read_fields = %w[name title storefrontAddress phoneNumbers websiteUri regularHours categories profile].join(",")
      locations_response = conn.get("https://mybusinessbusinessinformation.googleapis.com/v1/#{account_id}/locations") do |req|
        req.headers["Authorization"] = "Bearer #{access_token}"
        req.params["readMask"] = read_fields
      end

      Rails.logger.info "[Google OAuth] /locations status=#{locations_response.status} body=#{locations_response.body.inspect}"
      return nil unless locations_response.success?

      locations = locations_response.body["locations"]
      return nil if locations.blank?

      { account_id: account_id, locations: locations }
    end

    def google_client_id
      ENV.fetch("GOOGLE_CLIENT_ID") { Rails.application.credentials.dig(:google_client_id) }
    end

    def google_client_secret
      ENV.fetch("GOOGLE_CLIENT_SECRET") { Rails.application.credentials.dig(:google_client_secret) }
    end
  end
end
