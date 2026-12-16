require "rails_helper"

RSpec.describe "Webhooks::Instagram", type: :request do
  before do
    ENV["META_IG_VERIFY_TOKEN"] = "test_ig_verify_token"
    ENV["META_IG_APP_SECRET"] = "test_ig_app_secret"
  end

  after do
    ENV.delete("META_IG_VERIFY_TOKEN")
    ENV.delete("META_IG_APP_SECRET")
  end

  describe "GET /webhooks/instagram (verification)" do
    it "returns the challenge when token matches" do
      get "/webhooks/instagram", params: {
        "hub.mode" => "subscribe",
        "hub.verify_token" => "test_ig_verify_token",
        "hub.challenge" => "challenge_abc"
      }

      expect(response).to have_http_status(:ok)
      expect(response.body).to eq("challenge_abc")
    end

    it "returns 403 when token does not match" do
      get "/webhooks/instagram", params: {
        "hub.mode" => "subscribe",
        "hub.verify_token" => "wrong_token",
        "hub.challenge" => "challenge_abc"
      }

      expect(response).to have_http_status(:forbidden)
    end

    it "returns 403 when mode is not subscribe" do
      get "/webhooks/instagram", params: {
        "hub.mode" => "unsubscribe",
        "hub.verify_token" => "test_ig_verify_token",
        "hub.challenge" => "challenge_abc"
      }

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "POST /webhooks/instagram" do
    let!(:business) { create(:business) }
    let!(:ig_conn) do
      create(:platform_connection,
        platform: "instagram",
        platform_asset_id: "ig_biz_123",
        business: business,
        connection_type: "oauth",
        monitored: true,
        credentials_blob: { access_token: "ig_token", username: "testhandle" }.to_json)
    end

    let(:payload) do
      {
        "object" => "instagram",
        "entry" => [{
          "id" => "ig_biz_123",
          "messaging" => [{
            "sender" => { "id" => "ig_user_456" },
            "message" => { "mid" => "mid_ig_001", "text" => "Are you open today?" }
          }]
        }]
      }
    end

    def sign_payload(body)
      "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", "test_ig_app_secret", body)
    end

    it "enqueues ProcessWebhookJob with valid signature" do
      body = payload.to_json
      headers = {
        "CONTENT_TYPE" => "application/json",
        "HTTP_X_HUB_SIGNATURE_256" => sign_payload(body)
      }

      expect {
        post "/webhooks/instagram", params: body, headers: headers
      }.to have_enqueued_job(ProcessWebhookJob).with(business.id, "instagram", anything, anything)

      expect(response).to have_http_status(:ok)
    end

    it "returns 401 with invalid signature" do
      body = payload.to_json
      headers = {
        "CONTENT_TYPE" => "application/json",
        "HTTP_X_HUB_SIGNATURE_256" => "sha256=invalid"
      }

      post "/webhooks/instagram", params: body, headers: headers
      expect(response).to have_http_status(:unauthorized)
    end

    it "returns 401 with missing signature" do
      post "/webhooks/instagram",
        params: payload.to_json,
        headers: { "CONTENT_TYPE" => "application/json" }

      expect(response).to have_http_status(:unauthorized)
    end

    it "returns ok but does not enqueue when asset_id is unknown" do
      payload["entry"][0]["id"] = "unknown_ig_account"
      body = payload.to_json
      headers = {
        "CONTENT_TYPE" => "application/json",
        "HTTP_X_HUB_SIGNATURE_256" => sign_payload(body)
      }

      expect {
        post "/webhooks/instagram", params: body, headers: headers
      }.not_to have_enqueued_job(ProcessWebhookJob)

      expect(response).to have_http_status(:ok)
    end

    it "returns ok but does not enqueue when connection is not monitored" do
      ig_conn.update!(monitored: false)
      body = payload.to_json
      headers = {
        "CONTENT_TYPE" => "application/json",
        "HTTP_X_HUB_SIGNATURE_256" => sign_payload(body)
      }

      expect {
        post "/webhooks/instagram", params: body, headers: headers
      }.not_to have_enqueued_job(ProcessWebhookJob)

      expect(response).to have_http_status(:ok)
    end
  end
end
