require "rails_helper"

RSpec.describe "Oauth::Instagram", type: :request do
  let!(:user) { create(:user) }
  let!(:business) { create(:business, user: user) }

  before do
    sign_in(user)
    ENV["META_IG_APP_ID"] = "test_ig_app_id"
    ENV["META_IG_APP_SECRET"] = "test_ig_app_secret"
  end

  after do
    ENV.delete("META_IG_APP_ID")
    ENV.delete("META_IG_APP_SECRET")
  end

  describe "GET /oauth/instagram (redirect)" do
    it "redirects to Instagram authorization screen with correct params" do
      get "/oauth/instagram"

      expect(response).to have_http_status(:redirect)
      location = response.location
      expect(location).to include("instagram.com/oauth/authorize")
      expect(location).to include("client_id=test_ig_app_id")
      expect(location).to include("response_type=code")
      expect(location).to include("scope=instagram_business_basic")
      expect(location).to include("instagram_business_manage_messages")
      expect(location).to include("instagram_business_manage_comments")
      expect(location).to include("state=")
    end
  end

  # Stubs the full IG token exchange chain (code → short-lived → long-lived)
  def stub_ig_token_chain(short_lived: "ig_short_token", long_lived: "ig_long_lived_token", expires_in: 5_184_000)
    stub_request(:post, "https://api.instagram.com/oauth/access_token")
      .to_return(status: 200, body: { access_token: short_lived, user_id: "ig_user_123" }.to_json,
                 headers: { "Content-Type" => "application/json" })

    stub_request(:get, "https://graph.instagram.com/access_token")
      .with(query: hash_including("grant_type" => "ig_exchange_token"))
      .to_return(status: 200, body: { access_token: long_lived, token_type: "bearer", expires_in: expires_in }.to_json,
                 headers: { "Content-Type" => "application/json" })
  end

  def stub_ig_profile(user_id: "ig_user_123", username: "testhandle", name: "Test IG")
    stub_request(:get, "https://graph.instagram.com/v22.0/me")
      .with(query: hash_including("fields" => "user_id,username,name"))
      .to_return(status: 200, body: { user_id: user_id, username: username, name: name }.to_json,
                 headers: { "Content-Type" => "application/json" })
  end

  def stub_ig_subscription(user_id: "ig_user_123", access_token: "ig_long_lived_token")
    stub_request(:post, "https://graph.instagram.com/v22.0/#{user_id}/subscribed_apps")
      .with(query: hash_including(
        "subscribed_fields" => "messages,comments",
        "access_token" => access_token
      ))
      .to_return(status: 200, body: { success: true }.to_json,
                 headers: { "Content-Type" => "application/json" })
  end

  describe "GET /oauth/instagram/callback" do
    it "exchanges code for tokens, fetches profile, creates standalone IG connection" do
      stub_ig_token_chain
      stub_ig_profile
      stub_ig_subscription

      state = oauth_state_for("/oauth/instagram")
      get "/oauth/instagram/callback", params: { code: "ig_auth_code", state: state }

      expect(response).to redirect_to(business_path(business))
      expect(flash[:notice]).to include("Instagram connected!")
      expect(flash[:notice]).to include("@testhandle")

      ig_conn = business.instagram_connection
      expect(ig_conn).to be_present
      expect(ig_conn.platform).to eq("instagram")
      expect(ig_conn.platform_asset_id).to eq("ig_user_123")
      expect(ig_conn.access_token).to eq("ig_long_lived_token")
      expect(ig_conn.credentials["username"]).to eq("testhandle")
      expect(ig_conn.credentials["name"]).to eq("Test IG")
      expect(ig_conn.credentials["token_expires_at"]).to be_present
    end

    it "updates existing manual IG connection to OAuth" do
      ig_conn = create(:platform_connection, platform: "instagram", platform_asset_id: "ig_user_123",
                       business: business, connection_type: "manual")

      stub_ig_token_chain
      stub_ig_profile
      stub_ig_subscription

      state = oauth_state_for("/oauth/instagram")
      get "/oauth/instagram/callback", params: { code: "ig_auth_code", state: state }

      expect(response).to redirect_to(business_path(business))

      ig_conn.reload
      expect(ig_conn.connection_type).to eq("oauth")
      expect(ig_conn.access_token).to eq("ig_long_lived_token")
      expect(ig_conn.credentials["username"]).to eq("testhandle")
    end

    it "rejects callback with invalid state token" do
      get "/oauth/instagram/callback", params: { code: "auth_code", state: "forged_token" }

      expect(response).to be_redirect
      expect(flash[:alert]).to be_present
    end

    it "redirects with error when code exchange fails" do
      stub_request(:post, "https://api.instagram.com/oauth/access_token")
        .to_return(status: 400, body: { error_type: "OAuthException", error_message: "Invalid code" }.to_json,
                   headers: { "Content-Type" => "application/json" })

      state = oauth_state_for("/oauth/instagram")
      get "/oauth/instagram/callback", params: { code: "bad_code", state: state }

      expect(response).to redirect_to(business_path(business))
      expect(flash[:alert]).to include("Failed to connect Instagram")
    end

    it "falls back to short-lived token when long-lived exchange fails" do
      stub_request(:post, "https://api.instagram.com/oauth/access_token")
        .to_return(status: 200, body: { access_token: "ig_short_token", user_id: "ig_user_123" }.to_json,
                   headers: { "Content-Type" => "application/json" })

      stub_request(:get, "https://graph.instagram.com/access_token")
        .with(query: hash_including("grant_type" => "ig_exchange_token"))
        .to_return(status: 400, body: { error: { message: "Invalid token" } }.to_json,
                   headers: { "Content-Type" => "application/json" })

      stub_ig_profile
      stub_ig_subscription(access_token: "ig_short_token")

      state = oauth_state_for("/oauth/instagram")
      get "/oauth/instagram/callback", params: { code: "auth_code", state: state }

      expect(response).to redirect_to(business_path(business))
      expect(flash[:notice]).to include("Instagram connected!")
      ig_conn = business.instagram_connection
      expect(ig_conn.access_token).to eq("ig_short_token")
    end

    it "redirects with error when profile fetch fails" do
      stub_ig_token_chain

      stub_request(:get, "https://graph.instagram.com/v22.0/me")
        .with(query: hash_including("fields" => "user_id,username,name"))
        .to_return(status: 400, body: { error: { message: "Invalid token" } }.to_json,
                   headers: { "Content-Type" => "application/json" })

      state = oauth_state_for("/oauth/instagram")
      get "/oauth/instagram/callback", params: { code: "auth_code", state: state }

      expect(response).to redirect_to(business_path(business))
      expect(flash[:alert]).to include("Could not fetch profile")
    end
  end

  describe "DELETE /oauth/instagram" do
    it "destroys standalone IG connection" do
      create(:platform_connection, platform: "instagram", platform_asset_id: "ig_123",
             business: business, credentials_blob: { access_token: "ig_token", username: "handle" }.to_json,
             connection_type: "oauth", monitored: true)

      delete "/oauth/instagram"

      expect(response).to redirect_to(business_path(business))
      expect(flash[:notice]).to eq("Instagram disconnected.")
      expect(business.reload.instagram_connection).to be_nil
    end

    it "does not touch Facebook connection when destroying IG" do
      create(:platform_connection, :facebook, business: business)
      create(:platform_connection, platform: "instagram", platform_asset_id: "ig_456",
             business: business, connection_type: "oauth", monitored: true)

      delete "/oauth/instagram"

      expect(response).to redirect_to(business_path(business))
      expect(flash[:notice]).to eq("Instagram disconnected.")
      expect(business.reload.instagram_connection).to be_nil
      expect(business.facebook_connection).to be_present
    end

    it "shows alert when no IG connection exists" do
      delete "/oauth/instagram"

      expect(response).to redirect_to(business_path(business))
      expect(flash[:alert]).to eq("No OAuth Instagram connection found.")
    end
  end
end
