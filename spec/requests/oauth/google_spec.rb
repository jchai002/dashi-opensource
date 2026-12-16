require "rails_helper"

RSpec.describe "Oauth::Google", type: :request do
  let!(:user) { create(:user) }
  let!(:business) { create(:business, user: user) }

  before do
    sign_in(user)
    ENV["GOOGLE_CLIENT_ID"] = "test_client_id"
    ENV["GOOGLE_CLIENT_SECRET"] = "test_client_secret"
  end

  after do
    ENV.delete("GOOGLE_CLIENT_ID")
    ENV.delete("GOOGLE_CLIENT_SECRET")
  end

  describe "GET /oauth/google (redirect)" do
    it "redirects to Google consent screen with correct params" do
      get "/oauth/google"

      expect(response).to have_http_status(:redirect)
      location = response.location
      expect(location).to include("accounts.google.com/o/oauth2/v2/auth")
      expect(location).to include("client_id=test_client_id")
      expect(location).to include("state=")
      expect(location).to include("scope=")
    end
  end

  def stub_google_token_exchange
    stub_request(:post, "https://oauth2.googleapis.com/token")
      .to_return(status: 200, body: {
        access_token: "google_access_token",
        refresh_token: "google_refresh_token",
        token_type: "Bearer"
      }.to_json, headers: { "Content-Type" => "application/json" })
  end

  def stub_google_locations(locations:, account_id: "accounts/123")
    stub_request(:get, /mybusinessaccountmanagement\.googleapis\.com\/v1\/accounts/)
      .to_return(status: 200, body: {
        accounts: [ { "name" => account_id } ]
      }.to_json, headers: { "Content-Type" => "application/json" })

    stub_request(:get, /mybusinessbusinessinformation\.googleapis\.com/)
      .to_return(status: 200, body: {
        locations: locations
      }.to_json, headers: { "Content-Type" => "application/json" })
  end

  describe "GET /oauth/google/callback" do
    it "rejects callback with invalid state token" do
      get "/oauth/google/callback", params: { code: "auth_code", state: "forged_token" }

      expect(response).to be_redirect
      expect(flash[:alert]).to be_present
    end

    it "connects single location directly" do
      stub_google_token_exchange
      stub_google_locations(locations: [
        { "name" => "locations/456", "title" => "Test Biz" }
      ])
      # KB merge calls AI provider — stub it
      stub_request(:post, /generativelanguage\.googleapis\.com/)
        .to_return(status: 200, body: { status: "completed", steps: [ { type: "model_output", content: [ { type: "text", text: "merged kb" } ] } ] }.to_json,
                   headers: { "Content-Type" => "application/json" })

      state = oauth_state_for("/oauth/google")
      get "/oauth/google/callback", params: { code: "auth_code", state: state }

      expect(response).to redirect_to(business_path(business))
      expect(flash[:notice]).to include("Google Business Profile connected!")

      google_conn = business.platform_connections.find_by(platform: "google")
      expect(google_conn).to be_present
      expect(google_conn.platform_asset_id).to eq("locations/456")
    end

    it "redirects with error when token exchange fails" do
      stub_request(:post, "https://oauth2.googleapis.com/token")
        .to_return(status: 400, body: { error: "invalid_grant" }.to_json,
                   headers: { "Content-Type" => "application/json" })

      state = oauth_state_for("/oauth/google")
      get "/oauth/google/callback", params: { code: "bad_code", state: state }

      expect(response).to redirect_to(business_path(business))
      expect(flash[:alert]).to include("Failed to connect Google")
    end

    it "redirects with error when no locations found" do
      stub_google_token_exchange

      stub_request(:get, /mybusinessaccountmanagement\.googleapis\.com\/v1\/accounts/)
        .to_return(status: 200, body: { accounts: [ { "name" => "accounts/123" } ] }.to_json,
                   headers: { "Content-Type" => "application/json" })

      stub_request(:get, /mybusinessbusinessinformation\.googleapis\.com/)
        .to_return(status: 200, body: { locations: [] }.to_json,
                   headers: { "Content-Type" => "application/json" })

      state = oauth_state_for("/oauth/google")
      get "/oauth/google/callback", params: { code: "auth_code", state: state }

      expect(response).to redirect_to(business_path(business))
      expect(flash[:alert]).to include("No locations found")
    end
  end

  describe "DELETE /oauth/google" do
    it "destroys Google connections" do
      create(:platform_connection, platform: "google", platform_asset_id: "locations/456",
             business: business)

      delete "/oauth/google"

      expect(response).to redirect_to(business_path(business))
      expect(business.platform_connections.where(platform: "google")).to be_empty
    end
  end
end
