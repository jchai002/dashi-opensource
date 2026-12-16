# Handles the OAuth 2.0 flow for connecting Facebook Pages via Facebook
# Login for Business.
#
# Flow:
# 1. redirect:  sends owner to Facebook's consent screen with config_id
# 2. callback:  exchanges auth code through token chain
#               (short-lived → long-lived → page tokens),
#               then auto-connects ALL authorized pages
#
# Each connected page becomes a PlatformConnection with platform="facebook".
# Instagram is connected separately via Oauth::InstagramController using
# Instagram Business Login — no FB-based IG discovery here.
module Oauth
  class MetaController < Oauth::BaseController

    FB_AUTH_URL = "https://www.facebook.com/v22.0/dialog/oauth"
    FB_GRAPH_URL = "https://graph.facebook.com/v22.0"

    # GET /oauth/meta — redirect owner to Facebook consent screen
    def redirect
      business = current_business
      state = generate_oauth_state(business.id)
      auth_params = {
        client_id: meta_app_id,
        redirect_uri: oauth_meta_callback_url,
        response_type: "code",
        config_id: meta_config_id,
        state: state,
        display: "page"
      }

      redirect_to "#{FB_AUTH_URL}?#{auth_params.to_query}", allow_other_host: true
    end

    # GET /oauth/meta/callback — exchange code for tokens, auto-connect all pages
    def callback
      return unless verify_callback_state
      business = @oauth_business

      # Step 1: Exchange auth code for short-lived user token
      short_lived_token = exchange_code_for_token(params[:code])
      unless short_lived_token
        redirect_to business_path(business), alert: t("flash.facebook_connect_failed")
        return
      end

      # Step 2: Upgrade to long-lived user token (~60 days)
      long_lived_token = exchange_for_long_lived_token(short_lived_token)
      unless long_lived_token
        redirect_to business_path(business), alert: t("flash.facebook_token_failed")
        return
      end

      # Step 3: Get the Facebook user ID (needed for deauthorize callback lookup)
      fb_user_id = fetch_user_id(long_lived_token)

      # Step 4: Fetch all authorized pages
      pages = fetch_all_pages(long_lived_token)
      unless pages.present?
        redirect_to business_path(business), alert: t("flash.facebook_no_pages")
        return
      end

      # Auto-connect pages that have a valid token (skip pages the user
      # didn't grant full access to during the consent flow)
      pages_with_tokens = pages.select { |p| p["access_token"].present? }
      pages_with_tokens.each { |page| connect_page_for_business(business, page, fb_user_id: fb_user_id) }

      redirect_to business_path(business), notice: t("flash.facebook_connected", count: pages_with_tokens.size)
    end

    # DELETE /oauth/meta — revoke OAuth Facebook connections only.
    # Manually added pages (no token) are left in place.
    def destroy
      business = current_business
      oauth_conns = business.platform_connections.oauth.where(platform: "facebook")
      oauth_conns.each(&:revoke!)

      PlatformConnection.promote_next_default!(business, "facebook")

      redirect_to business_path(business), notice: t("flash.facebook_disconnected", count: oauth_conns.size)
    end

    private

    # Creates a PlatformConnection for a Facebook Page and subscribes it
    # to webhooks. Instagram is connected separately via the standalone
    # Instagram Business Login flow (Oauth::InstagramController).
    def connect_page_for_business(business, page_data, fb_user_id: nil)
      fb_conn = PlatformConnection.find_or_initialize_by(
        platform: "facebook",
        platform_asset_id: page_data["id"]
      )

      fb_conn.transfer_conversations_to!(business)
      fb_conn.business = business
      creds = { "access_token" => page_data["access_token"], "name" => page_data["name"] }
      creds["fb_user_id"] = fb_user_id if fb_user_id
      fb_conn.credentials = creds
      fb_conn.status = "active"
      fb_conn.connection_type = "oauth"
      # OAuth connections always take over monitoring — only OAuth can receive
      # webhooks/DMs. Clear any manual connection's monitored flag.
      business.platform_connections.active.where(platform: "facebook").where.not(id: fb_conn.id).update_all(monitored: false)
      fb_conn.monitored = true
      fb_conn.default_posting_target = true unless business.platform_connections.active.where(platform: "facebook", default_posting_target: true).exists?
      fb_conn.save!

      subscribe_page_to_webhooks(fb_conn)
    end

    # POST /oauth/access_token — exchanges the authorization code for a short-lived user token.
    def exchange_code_for_token(code)
      response = graph_conn.post("/v22.0/oauth/access_token") do |req|
        req.body = {
          client_id: meta_app_id,
          client_secret: meta_app_secret,
          code: code,
          redirect_uri: oauth_meta_callback_url
        }
      end

      return nil unless response.success?

      response.body["access_token"]
    end

    # GET /oauth/access_token with grant_type=fb_exchange_token — upgrades
    # the short-lived token to a long-lived one (~60 days).
    def exchange_for_long_lived_token(short_lived_token)
      response = graph_conn.get("/v22.0/oauth/access_token") do |req|
        req.params = {
          grant_type: "fb_exchange_token",
          client_id: meta_app_id,
          client_secret: meta_app_secret,
          fb_exchange_token: short_lived_token
        }
      end

      return nil unless response.success?

      response.body["access_token"]
    end

    # GET /me — returns the Facebook user ID of the person who authorized.
    # Stored in credentials so the deauthorize callback can find connections.
    def fetch_user_id(token)
      response = graph_conn.get("/v22.0/me") do |req|
        req.params = { access_token: token, fields: "id" }
      end

      return nil unless response.success?

      response.body["id"]
    rescue StandardError => e
      Rails.logger.warn "[Meta OAuth] Failed to fetch user ID: #{e.message}"
      nil
    end

    # Fetches all Pages the user can manage — both personal pages (via
    # /me/accounts) and pages owned by Business Portfolios the user belongs
    # to (via /me/businesses → /{biz}/owned_pages). Deduplicates by page ID.
    def fetch_all_pages(long_lived_user_token)
      pages_by_id = {}

      # 1. Personal pages — /me/accounts
      personal = fetch_personal_pages(long_lived_user_token)
      personal.each { |p| pages_by_id[p["id"]] = p }

      # 2. Business Portfolio pages — /me/businesses → /{biz}/owned_pages
      portfolio = fetch_business_portfolio_pages(long_lived_user_token)
      portfolio.each { |p| pages_by_id[p["id"]] ||= p }

      pages = pages_by_id.values
      Rails.logger.info "[Meta OAuth] Total unique pages: #{pages.size} (#{personal.size} personal, #{portfolio.size} portfolio)"

      pages.presence
    end

    # GET /me/accounts — returns pages where the authenticated user is an admin.
    def fetch_personal_pages(token)
      response = graph_conn.get("/v22.0/me/accounts") do |req|
        req.params = { access_token: token }
      end

      Rails.logger.info "[Meta OAuth] /me/accounts status=#{response.status} body=#{response.body.inspect}"
      return [] unless response.success?

      (response.body["data"] || []).map { |p| { "id" => p["id"], "name" => p["name"], "access_token" => p["access_token"] } }
    end

    # Queries /me/businesses for portfolio IDs, then /{biz_id}/owned_pages
    # for each portfolio. Returns pages owned by Business Portfolios.
    def fetch_business_portfolio_pages(token)
      biz_response = graph_conn.get("/v22.0/me/businesses") do |req|
        req.params = { access_token: token }
      end

      Rails.logger.info "[Meta OAuth] /me/businesses status=#{biz_response.status} body=#{biz_response.body.inspect}"
      return [] unless biz_response.success?

      businesses = biz_response.body["data"] || []
      return [] if businesses.empty?

      pages = []
      businesses.each do |biz|
        pg_response = graph_conn.get("/v22.0/#{biz['id']}/owned_pages") do |req|
          req.params = { access_token: token, fields: "id,name,access_token" }
        end

        Rails.logger.info "[Meta OAuth] /#{biz['id']}/owned_pages status=#{pg_response.status} body=#{pg_response.body.inspect}"
        next unless pg_response.success?

        (pg_response.body["data"] || []).each do |p|
          pages << { "id" => p["id"], "name" => p["name"], "access_token" => p["access_token"] }
        end
      end

      pages
    end

    # POST /{page_id}/subscribed_apps — subscribes the Page to Messenger + feed webhooks.
    # "feed" is needed to receive comment notifications on Page posts.
    def subscribe_page_to_webhooks(fb_conn)
      response = graph_conn.post("/v22.0/#{fb_conn.platform_asset_id}/subscribed_apps") do |req|
        req.params = { access_token: fb_conn.access_token }
        req.body = {
          subscribed_fields: "messages,messaging_postbacks,message_deliveries,message_reads,feed"
        }
      end

      if response.success?
        Rails.logger.info "[Meta OAuth] Page #{fb_conn.platform_asset_id} subscribed to webhooks"
      else
        Rails.logger.warn "[Meta OAuth] Webhook subscription failed: #{response.body}"
      end
    rescue StandardError => e
      Rails.logger.warn "[Meta OAuth] Webhook subscription error: #{e.message}"
    end

    # Shared Faraday connection for Graph API calls
    def graph_conn
      @graph_conn ||= Faraday.new(url: "https://graph.facebook.com") do |f|
        f.request :json
        f.response :json
      end
    end

    def meta_app_id
      ENV.fetch("META_APP_ID") { Rails.application.credentials.dig(:meta_app_id) }
    end

    def meta_app_secret
      ENV.fetch("META_APP_SECRET") { Rails.application.credentials.dig(:meta_app_secret) }
    end

    def meta_config_id
      ENV.fetch("META_CONFIG_ID") { Rails.application.credentials.dig(:meta_config_id) }
    end
  end
end
