require "rails_helper"

RSpec.describe "Webhooks::Meta", type: :request do
  before do
    ENV["META_VERIFY_TOKEN"] = "test_verify_token"
    ENV["META_APP_SECRET"] = "test_app_secret"
  end

  after do
    ENV.delete("META_VERIFY_TOKEN")
    ENV.delete("META_APP_SECRET")
  end

  describe "GET /webhooks/meta (verification)" do
    it "returns the challenge when token matches" do
      get "/webhooks/meta", params: {
        "hub.mode" => "subscribe",
        "hub.verify_token" => "test_verify_token",
        "hub.challenge" => "challenge_123"
      }

      expect(response).to have_http_status(:ok)
      expect(response.body).to eq("challenge_123")
    end

    it "returns 403 when token does not match" do
      get "/webhooks/meta", params: {
        "hub.mode" => "subscribe",
        "hub.verify_token" => "wrong_token",
        "hub.challenge" => "challenge_123"
      }

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe "POST /webhooks/meta" do
    let!(:business) { create(:business, :with_facebook) }

    let(:payload) do
      {
        "entry" => [{
          "id" => business.facebook_connection.platform_asset_id,
          "messaging" => [{
            "sender" => { "id" => "user_456" },
            "message" => { "mid" => "mid_789", "text" => "Hello" }
          }]
        }]
      }
    end

    def sign_payload(body)
      "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", "test_app_secret", body)
    end

    it "enqueues ProcessWebhookJob with valid signature" do
      body = payload.to_json
      headers = {
        "CONTENT_TYPE" => "application/json",
        "HTTP_X_HUB_SIGNATURE_256" => sign_payload(body)
      }

      expect {
        post "/webhooks/meta", params: body, headers: headers
      }.to have_enqueued_job(ProcessWebhookJob)

      expect(response).to have_http_status(:ok)
    end

    it "returns ok but does not enqueue when page_id is unknown" do
      payload["entry"][0]["id"] = "unknown_page"
      body = payload.to_json
      headers = {
        "CONTENT_TYPE" => "application/json",
        "HTTP_X_HUB_SIGNATURE_256" => sign_payload(body)
      }

      expect {
        post "/webhooks/meta", params: body, headers: headers
      }.not_to have_enqueued_job(ProcessWebhookJob)

      expect(response).to have_http_status(:ok)
    end

    it "returns 401 with invalid signature" do
      body = payload.to_json
      headers = {
        "CONTENT_TYPE" => "application/json",
        "HTTP_X_HUB_SIGNATURE_256" => "sha256=invalid"
      }

      post "/webhooks/meta", params: body, headers: headers
      expect(response).to have_http_status(:unauthorized)
    end

    it "returns 401 with missing signature" do
      post "/webhooks/meta",
        params: payload.to_json,
        headers: { "CONTENT_TYPE" => "application/json" }

      expect(response).to have_http_status(:unauthorized)
    end

    it "returns ok but does not enqueue when page is not monitored" do
      business.facebook_connection.update!(monitored: false)
      body = payload.to_json
      headers = {
        "CONTENT_TYPE" => "application/json",
        "HTTP_X_HUB_SIGNATURE_256" => sign_payload(body)
      }

      expect {
        post "/webhooks/meta", params: body, headers: headers
      }.not_to have_enqueued_job(ProcessWebhookJob)

      expect(response).to have_http_status(:ok)
    end
  end

  describe "POST /webhooks/meta (Facebook comments)" do
    let!(:business) { create(:business, :with_facebook) }

    let(:comment_payload) do
      {
        "object" => "page",
        "entry" => [{
          "id" => business.facebook_connection.platform_asset_id,
          "changes" => [{
            "field" => "feed",
            "value" => {
              "item" => "comment",
              "verb" => "add",
              "comment_id" => "123_456",
              "post_id" => "123_000",
              "from" => { "id" => "user_789", "name" => "Jane" },
              "message" => "Nice!"
            }
          }]
        }]
      }
    end

    def sign_payload(body)
      "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", "test_app_secret", body)
    end

    it "routes comment webhooks with webhook_type 'comment'" do
      body = comment_payload.to_json
      headers = {
        "CONTENT_TYPE" => "application/json",
        "HTTP_X_HUB_SIGNATURE_256" => sign_payload(body)
      }

      expect {
        post "/webhooks/meta", params: body, headers: headers
      }.to have_enqueued_job(ProcessWebhookJob).with(business.id, "facebook", anything, "comment")

      expect(response).to have_http_status(:ok)
    end
  end

  describe "POST /webhooks/meta (Instagram DMs via Messenger product)" do
    let!(:business) { create(:business, :with_instagram) }

    let(:ig_payload) do
      {
        "object" => "instagram",
        "entry" => [{
          "id" => business.instagram_connection.platform_asset_id,
          "messaging" => [{
            "sender" => { "id" => "ig_user_123" },
            "message" => { "mid" => "mid_ig_001", "text" => "open today?" }
          }]
        }]
      }
    end

    def sign_payload(body)
      "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", "test_app_secret", body)
    end

    it "routes Instagram DMs to the instagram platform connection" do
      body = ig_payload.to_json
      headers = {
        "CONTENT_TYPE" => "application/json",
        "HTTP_X_HUB_SIGNATURE_256" => sign_payload(body)
      }

      expect {
        post "/webhooks/meta", params: body, headers: headers
      }.to have_enqueued_job(ProcessWebhookJob).with(business.id, "instagram", anything, "dm")

      expect(response).to have_http_status(:ok)
    end
  end
end
