# Handles the OAuth 2.0 flow for connecting Instagram accounts via
# Instagram Business Login.
#
# Flow:
# 1. redirect:  sends owner to Instagram's consent screen
# 2. callback:  exchanges auth code → short-lived token → long-lived token (60 days),
#               fetches IG profile, creates PlatformConnection
# 3. destroy:   disconnects the OAuth IG connection
module Oauth
  class InstagramController < Oauth::BaseController

    IG_AUTH_URL = "https://www.instagram.com/oauth/authorize"
    IG_API_URL  = "https://api.instagram.com"
    IG_GRAPH_URL = "https://graph.instagram.com"

    # GET /oauth/instagram — redirect owner to Instagram consent screen
    def redirect
      business = current_business
      state = generate_oauth_state(business.id)
      auth_params = {
        client_id: ig_app_id,
        redirect_uri: oauth_instagram_callback_url,
        response_type: "code",
        scope: "instagram_business_basic,instagram_business_manage_messages,instagram_business_manage_comments,instagram_business_content_publish",
        state: state,
        display: "page"
      }

      redirect_to "#{IG_AUTH_URL}?#{auth_params.to_query}", allow_other_host: true
    end

    # GET /oauth/instagram/callback — exchange code for tokens, create connection
    def callback
      return unless verify_callback_state
      business = @oauth_business

      # Step 1: Exchange auth code for short-lived token
      token_result = exchange_code_for_token(params[:code])
      unless token_result
        redirect_to business_path(business), alert: t("flash.instagram_connect_failed")
        return
      end

      # Step 2: Try to upgrade to long-lived token (60 days).
      # Instagram Business Login tokens may not support ig_exchange_token,
      # so fall back to the short-lived token if this fails.
      long_lived_result = exchange_for_long_lived_token(token_result[:token])
      final_token = long_lived_result&.dig(:token) || token_result[:token]
      expires_at = long_lived_result&.dig(:expires_at) || (Time.current + 1.hour)

      # Step 3: Fetch IG profile (user_id, username, name)
      profile = fetch_ig_profile(final_token)
      unless profile
        redirect_to business_path(business), alert: t("flash.instagram_profile_failed")
        return
      end

      # Step 4: Create or update PlatformConnection
      ig_conn = PlatformConnection.find_or_initialize_by(
        platform: "instagram",
        platform_asset_id: profile[:user_id]
      )

      ig_conn.transfer_conversations_to!(business)
      ig_conn.business = business
      ig_conn.status = "active"
      ig_conn.connection_type = "oauth"
      # OAuth connections always take over monitoring — only OAuth can receive
      # webhooks/DMs. Clear any manual connection's monitored flag.
      business.platform_connections.active.where(platform: "instagram").where.not(id: ig_conn.id).update_all(monitored: false)
      ig_conn.monitored = true
      ig_conn.default_posting_target = true unless business.platform_connections.active.where(platform: "instagram", default_posting_target: true).where.not(id: ig_conn.id).exists?
      ig_conn.credentials = {
        "access_token" => final_token,
        "token_expires_at" => expires_at.iso8601,
        "username" => profile[:username],
        "name" => profile[:name]
      }.compact
      ig_conn.save!

      # Step 5: Subscribe to webhooks so Meta delivers DMs and comments
      subscribe_to_webhooks(profile[:user_id], final_token)

      redirect_to business_path(business), notice: t("flash.instagram_connected", username: profile[:username])
    end

    # DELETE /oauth/instagram — disconnect the OAuth-connected IG account only.
    # Manually added connections are left in place.
    def destroy
      business = current_business
      oauth_conn = business.platform_connections.active.oauth
                           .find_by(platform: "instagram")

      unless oauth_conn
        redirect_to business_path(business), alert: t("flash.instagram_no_connection")
        return
      end

      was_default_posting_target = oauth_conn.default_posting_target?
      oauth_conn.destroy!

      PlatformConnection.promote_next_default!(business, "instagram") if was_default_posting_target

      redirect_to business_path(business), notice: t("flash.instagram_disconnected")
    end

    private

    # POST /{ig_user_id}/subscribed_apps — subscribes the IG account to
    # webhooks so Meta delivers DM and comment notifications to our endpoint.
    def subscribe_to_webhooks(ig_user_id, access_token)
      response = ig_graph_conn.post("/v22.0/#{ig_user_id}/subscribed_apps") do |req|
        req.params = {
          subscribed_fields: "messages,comments",
          access_token: access_token
        }
      end

      if response.success?
        Rails.logger.info "[IG OAuth] Webhook subscription enabled for #{ig_user_id}"
      else
        Rails.logger.warn "[IG OAuth] Webhook subscription failed for #{ig_user_id}: #{response.body}"
      end
    end

    # POST https://api.instagram.com/oauth/access_token — exchanges the
    # authorization code for a short-lived token.
    def exchange_code_for_token(code)
      response = ig_api_conn.post("/oauth/access_token") do |req|
        req.body = {
          client_id: ig_app_id,
          client_secret: ig_app_secret,
          grant_type: "authorization_code",
          redirect_uri: oauth_instagram_callback_url,
          code: code
        }
      end

      Rails.logger.info "[IG OAuth] Short-lived token exchange: status=#{response.status} body=#{response.body.inspect}"
      return nil unless response.success?

      { token: response.body["access_token"], user_id: response.body["user_id"] }
    end

    # Attempts to exchange a short-lived token for a long-lived one (~60 days).
    # Returns nil on failure — caller should fall back to using the short-lived token.
    def exchange_for_long_lived_token(short_lived_token)
      conn = Faraday.new(url: IG_GRAPH_URL) { |f| f.response :json }
      response = conn.get("/access_token") do |req|
        req.params = {
          grant_type: "ig_exchange_token",
          client_secret: ig_app_secret,
          access_token: short_lived_token
        }
      end

      Rails.logger.info "[IG OAuth] Long-lived token exchange: status=#{response.status} body=#{response.body.inspect}"
      return nil unless response.success?

      expires_in = response.body["expires_in"] || 5_184_000  # default 60 days
      {
        token: response.body["access_token"],
        expires_at: Time.current + expires_in.to_i.seconds
      }
    end

    # GET https://graph.instagram.com/v22.0/me — fetches the IG user's
    # ID, username, and display name.
    def fetch_ig_profile(access_token)
      response = ig_graph_conn.get("/v22.0/me") do |req|
        req.params = { fields: "user_id,username,name", access_token: access_token }
      end

      Rails.logger.info "[IG OAuth] Profile fetch: status=#{response.status} body=#{response.body.inspect}"
      return nil unless response.success?

      data = response.body
      { user_id: data["user_id"], username: data["username"], name: data["name"] }
    rescue StandardError => e
      Rails.logger.warn "[IG OAuth] Profile fetch failed: #{e.message}"
      nil
    end

    # Faraday connection for api.instagram.com (token exchange)
    def ig_api_conn
      @ig_api_conn ||= Faraday.new(url: IG_API_URL) do |f|
        f.request :url_encoded
        f.response :json
      end
    end

    # Faraday connection for graph.instagram.com (profile fetch).
    # No f.request :json — Instagram's API rejects requests with
    # Content-Type: application/json on GET endpoints.
    def ig_graph_conn
      @ig_graph_conn ||= Faraday.new(url: IG_GRAPH_URL) do |f|
        f.response :json
      end
    end

    def ig_app_id
      ENV.fetch("META_IG_APP_ID") { ENV.fetch("META_APP_ID") { Rails.application.credentials.dig(:meta_ig_app_id) } }
    end

    def ig_app_secret
      ENV.fetch("META_IG_APP_SECRET") { ENV.fetch("META_APP_SECRET") { Rails.application.credentials.dig(:meta_ig_app_secret) } }
    end
  end
end
