# Verifies browser-based OAuth can hand off a one-time code to native mobile auth.
require "rails_helper"

RSpec.describe "Api::Mobile::V1 OAuth", type: :request do
  before do
    OmniAuth.config.mock_auth[:google] = OmniAuth::AuthHash.new(
      provider: "google",
      uid: "google_123",
      info: { email: "oauth@example.com", name: "OAuth Owner", image: "https://example.com/avatar.png" }
    )
  end

  after do
    OmniAuth.config.mock_auth[:google] = nil
  end

  describe "GET /api/mobile/v1/oauth/:provider/start" do
    it "stores mobile OAuth context and renders a POST bridge to OmniAuth" do
      get "/api/mobile/v1/oauth/google/start",
        params: {
          redirect_uri: "dashi://oauth/callback",
          device_name: "Example Owner's iPhone"
        },
        headers: { "User-Agent" => "DashiMobile/1.0" }

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/html")
      expect(response.body).to include('action="/auth/google"')
      expect(response.body).to include('name="authenticity_token"')
      expect(response.body).to include('name="prompt" value="select_account"')
      expect(response.body).to include("<script nonce=")
      expect(response.body).to include("submitOauthForm")
      expect(response.body).not_to include("Continuing to")
    end

    it "supports a JSON preflight check before opening the browser drawer" do
      get "/api/mobile/v1/oauth/google/start",
        params: {
          redirect_uri: "dashi://oauth/callback",
          check: "1"
        },
        headers: { "User-Agent" => "DashiMobile/1.0" },
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body).to eq({ "ok" => true, "provider" => "google" })
      expect(session[:mobile_oauth]).to be_blank
    end

    it "rejects unsupported providers" do
      get "/api/mobile/v1/oauth/facebook/start",
        params: { redirect_uri: "dashi://oauth/callback" },
        headers: { "X-Locale" => "zh-TW" },
        as: :json

      expect(response).to have_http_status(:not_found)
      expect(json_body.dig("error", "code")).to eq("unsupported_oauth_provider")
      expect(json_body.dig("error", "message")).to eq("不支援的 OAuth 提供者。")
    end

    it "returns JSON when required OAuth params are missing" do
      get "/api/mobile/v1/oauth/google/start", as: :json

      expect(response).to have_http_status(:bad_request)
      expect(response.media_type).to eq("application/json")
      expect(json_body.dig("error", "code")).to eq("parameter_missing")
    end

    it "rejects unsafe redirect URIs" do
      get "/api/mobile/v1/oauth/google/start",
        params: { redirect_uri: "https://evil.example/callback" }

      expect(response).to have_http_status(:unprocessable_content)
      expect(json_body.dig("error", "code")).to eq("invalid_redirect_uri")
    end
  end

  describe "OAuth callback + exchange" do
    it "redirects mobile OAuth callbacks to the app with a one-time code" do
      get "/api/mobile/v1/oauth/google/start",
        params: {
          redirect_uri: "dashi://oauth/callback",
          device_name: "Example Owner's iPhone"
        },
        headers: { "User-Agent" => "DashiMobile/1.0" }

      expect {
        get "/auth/google/callback"
      }.to change(User, :count).by(1)
        .and change(Business, :count).by(1)
        .and change(MobileOauthExchange, :count).by(1)

      expect(response).to have_http_status(:redirect)
      expect(response.location).to start_with("dashi://oauth/callback?code=")

      raw_code = CGI.parse(URI.parse(response.location).query)["code"].first
      exchange = MobileOauthExchange.last
      expect(exchange.user.email).to eq("oauth@example.com")
      expect(exchange.device_name).to eq("Example Owner's iPhone")
      expect(exchange.user_agent).to eq("DashiMobile/1.0")
      expect(MobileOauthExchange.find_redeemable(raw_code)).to eq(exchange)
    end

    it "exchanges the one-time code for a mobile bearer token and profile" do
      get "/api/mobile/v1/oauth/google/start",
        params: {
          redirect_uri: "dashi://oauth/callback",
          device_name: "Example Owner's iPhone"
        },
        headers: { "User-Agent" => "DashiMobile/1.0" }
      get "/auth/google/callback"
      raw_code = CGI.parse(URI.parse(response.location).query)["code"].first

      expect {
        post "/api/mobile/v1/oauth/exchange",
          params: { code: raw_code, device_name: "Example Owner's iPhone" },
          headers: { "User-Agent" => "DashiMobile/1.0" },
          as: :json
      }.to change(MobileSession, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(json_body["token_type"]).to eq("Bearer")
      expect(json_body["token"]).to be_present
      expect(json_body.dig("profile", "user", "email")).to eq("oauth@example.com")

      mobile_session = MobileSession.last
      expect(mobile_session.device_name).to eq("Example Owner's iPhone")
      expect(MobileSession.find_by_raw_token(json_body["token"])).to eq(mobile_session)

      post "/api/mobile/v1/oauth/exchange",
        params: { code: raw_code },
        as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(json_body.dig("error", "code")).to eq("oauth_code_invalid")
    end

    it "redirects mobile OAuth failures back to the app with an error" do
      get "/api/mobile/v1/oauth/google/start",
        params: { redirect_uri: "dashi://oauth/callback" }

      get "/auth/failure", params: { message: "access_denied" }

      expect(response).to have_http_status(:redirect)
      expect(response.location).to include("dashi://oauth/callback?")
      expect(response.location).to include("error=oauth_failed")
    end
  end

  def json_body
    JSON.parse(response.body)
  end
end
