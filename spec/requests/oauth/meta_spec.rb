require "rails_helper"

RSpec.describe "Oauth::Meta", type: :request do
  let!(:user) { create(:user) }
  let!(:business) { create(:business, user: user) }

  before do
    sign_in(user)
    ENV["META_APP_ID"] = "test_app_id"
    ENV["META_APP_SECRET"] = "test_app_secret"
    ENV["META_CONFIG_ID"] = "test_config_id"
  end

  after do
    ENV.delete("META_APP_ID")
    ENV.delete("META_APP_SECRET")
    ENV.delete("META_CONFIG_ID")
  end

  describe "GET /oauth/meta (redirect)" do
    it "redirects to Facebook authorization dialog with config_id" do
      get "/oauth/meta"

      expect(response).to have_http_status(:redirect)
      location = response.location
      expect(location).to include("facebook.com/v22.0/dialog/oauth")
      expect(location).to include("config_id=test_config_id")
      expect(location).to include("client_id=test_app_id")
      expect(location).to include("state=")
      expect(location).to include("response_type=code")
      expect(location).not_to include("scope=")
    end
  end

  # Helper to stub the full token chain (code -> short-lived -> long-lived)
  # Also stubs /me/businesses to return no portfolios by default.
  def stub_token_chain
      stub_request(:post, "https://graph.facebook.com/v22.0/oauth/access_token")
        .to_return(status: 200, body: { access_token: "short_lived_token", token_type: "bearer" }.to_json,
                   headers: { "Content-Type" => "application/json" })

      stub_request(:get, /graph\.facebook\.com\/v22\.0\/oauth\/access_token/)
        .with(query: hash_including("grant_type" => "fb_exchange_token"))
        .to_return(status: 200, body: { access_token: "long_lived_token", token_type: "bearer", expires_in: 5184000 }.to_json,
                   headers: { "Content-Type" => "application/json" })

      stub_request(:get, /graph\.facebook\.com\/v22\.0\/me\/businesses/)
        .to_return(status: 200, body: { data: [] }.to_json,
                   headers: { "Content-Type" => "application/json" })

      # fetch_user_id calls GET /me to get the Facebook user ID
      stub_request(:get, "https://graph.facebook.com/v22.0/me")
        .with(query: hash_including("fields" => "id"))
        .to_return(status: 200, body: { id: "fb_user_789" }.to_json,
                   headers: { "Content-Type" => "application/json" })
  end

  describe "GET /oauth/meta/callback" do
    it "auto-connects single page and subscribes webhooks (no IG discovery)" do
      stub_token_chain

      stub_request(:get, /graph\.facebook\.com\/v22\.0\/me\/accounts/)
        .to_return(status: 200, body: {
          data: [{ id: "page_123", access_token: "page_token_forever", name: "Test Page" }]
        }.to_json, headers: { "Content-Type" => "application/json" })

      stub_request(:post, /graph\.facebook\.com\/v22\.0\/page_123\/subscribed_apps/)
        .to_return(status: 200, body: { success: true }.to_json,
                   headers: { "Content-Type" => "application/json" })

      state = oauth_state_for("/oauth/meta")
      get "/oauth/meta/callback", params: { code: "auth_code_123", state: state }

      expect(response).to redirect_to(business_path(business))
      expect(flash[:notice]).to eq("Facebook connected! 1 page(s) linked.")

      fb_conn = business.facebook_connection
      expect(fb_conn).to be_present
      expect(fb_conn.platform_asset_id).to eq("page_123")
      expect(fb_conn.access_token).to eq("page_token_forever")
      expect(fb_conn.credentials["fb_user_id"]).to eq("fb_user_789")

      # Instagram is connected separately via Instagram Business Login
      expect(business.instagram_connection).to be_nil
    end

    it "auto-connects all pages when multiple pages returned" do
      stub_token_chain

      stub_request(:get, /graph\.facebook\.com\/v22\.0\/me\/accounts/)
        .to_return(status: 200, body: {
          data: [
            { id: "page_a", access_token: "token_a", name: "Page A" },
            { id: "page_b", access_token: "token_b", name: "Page B" }
          ]
        }.to_json, headers: { "Content-Type" => "application/json" })

      stub_request(:post, /graph\.facebook\.com\/v22\.0\/page_a\/subscribed_apps/)
        .to_return(status: 200, body: { success: true }.to_json, headers: { "Content-Type" => "application/json" })
      stub_request(:post, /graph\.facebook\.com\/v22\.0\/page_b\/subscribed_apps/)
        .to_return(status: 200, body: { success: true }.to_json, headers: { "Content-Type" => "application/json" })

      state = oauth_state_for("/oauth/meta")
      get "/oauth/meta/callback", params: { code: "auth_code", state: state }

      expect(response).to redirect_to(business_path(business))
      expect(flash[:notice]).to include("2 page(s) linked")

      conns = business.platform_connections.where(platform: "facebook")
      expect(conns.count).to eq(2)
      expect(conns.pluck(:platform_asset_id)).to contain_exactly("page_a", "page_b")
    end

    it "connects pages from Business Portfolio when /me/accounts is empty" do
      stub_token_chain

      stub_request(:get, /graph\.facebook\.com\/v22\.0\/me\/accounts/)
        .to_return(status: 200, body: { data: [] }.to_json,
                   headers: { "Content-Type" => "application/json" })

      stub_request(:get, /graph\.facebook\.com\/v22\.0\/me\/businesses/)
        .to_return(status: 200, body: {
          data: [{ id: "biz_100", name: "My Portfolio" }]
        }.to_json, headers: { "Content-Type" => "application/json" })

      stub_request(:get, /graph\.facebook\.com\/v22\.0\/biz_100\/owned_pages/)
        .to_return(status: 200, body: {
          data: [{ id: "page_biz", access_token: "biz_page_token", name: "Biz Page" }]
        }.to_json, headers: { "Content-Type" => "application/json" })

      stub_request(:post, /graph\.facebook\.com\/v22\.0\/page_biz\/subscribed_apps/)
        .to_return(status: 200, body: { success: true }.to_json,
                   headers: { "Content-Type" => "application/json" })

      state = oauth_state_for("/oauth/meta")
      get "/oauth/meta/callback", params: { code: "auth_code", state: state }

      expect(response).to redirect_to(business_path(business))
      expect(flash[:notice]).to include("1 page(s) linked")

      fb_conn = business.facebook_connection
      expect(fb_conn.platform_asset_id).to eq("page_biz")
      expect(fb_conn.credentials["name"]).to eq("Biz Page")
    end

    it "rejects callback with invalid state token" do
      get "/oauth/meta/callback", params: { code: "auth_code", state: "forged_token" }

      expect(response).to be_redirect
      expect(flash[:alert]).to be_present
    end

    it "redirects with error when code exchange fails" do
      stub_request(:post, "https://graph.facebook.com/v22.0/oauth/access_token")
        .to_return(status: 400, body: { error: { message: "Invalid code" } }.to_json,
                   headers: { "Content-Type" => "application/json" })

      state = oauth_state_for("/oauth/meta")
      get "/oauth/meta/callback", params: { code: "bad_code", state: state }

      expect(response).to redirect_to(business_path(business))
      expect(flash[:alert]).to include("Failed to connect Facebook")
    end

    it "redirects with error when no pages found" do
      stub_token_chain

      stub_request(:get, /graph\.facebook\.com\/v22\.0\/me\/accounts/)
        .to_return(status: 200, body: { data: [] }.to_json,
                   headers: { "Content-Type" => "application/json" })

      state = oauth_state_for("/oauth/meta")
      get "/oauth/meta/callback", params: { code: "auth_code", state: state }

      expect(response).to redirect_to(business_path(business))
      expect(flash[:alert]).to include("No Pages found")
    end

    it "connects page and subscribes webhooks" do
      stub_token_chain

      stub_request(:get, /graph\.facebook\.com\/v22\.0\/me\/accounts/)
        .to_return(status: 200, body: {
          data: [{ id: "page_789", access_token: "page_token", name: "Test Page" }]
        }.to_json, headers: { "Content-Type" => "application/json" })

      stub_request(:post, /graph\.facebook\.com\/v22\.0\/page_789\/subscribed_apps/)
        .to_return(status: 200, body: { success: true }.to_json,
                   headers: { "Content-Type" => "application/json" })

      state = oauth_state_for("/oauth/meta")
      get "/oauth/meta/callback", params: { code: "auth_code", state: state }

      expect(response).to redirect_to(business_path(business))

      fb_conn = business.facebook_connection
      expect(fb_conn.platform_asset_id).to eq("page_789")
      expect(fb_conn.access_token).to eq("page_token")
    end
  end

end
