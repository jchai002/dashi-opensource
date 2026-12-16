require "rails_helper"

RSpec.describe "Webhooks::MetaDeauth", type: :request do
  let(:app_secret) { "test_app_secret" }

  before { ENV["META_APP_SECRET"] = app_secret }
  after  { ENV.delete("META_APP_SECRET") }

  # Build a signed_request the same way Meta does: base64url(HMAC-SHA256).base64url(JSON)
  def build_signed_request(payload, secret: app_secret)
    encoded_payload = Base64.urlsafe_encode64(payload.to_json, padding: false)
    sig = OpenSSL::HMAC.digest("SHA256", secret, encoded_payload)
    encoded_sig = Base64.urlsafe_encode64(sig, padding: false)
    "#{encoded_sig}.#{encoded_payload}"
  end

  describe "POST /webhooks/meta/deauth" do
    let(:business) { create(:business) }
    let!(:fb_conn) do
      create(:platform_connection, :facebook, business: business,
        credentials_blob: { "access_token" => "tok", "fb_user_id" => "12345" }.to_json)
    end
    it "revokes connections matching the deauthorized user" do
      signed = build_signed_request({ "user_id" => "12345", "algorithm" => "HMAC-SHA256" })

      post "/webhooks/meta/deauth", params: { signed_request: signed }

      expect(response).to have_http_status(:ok)
      expect(fb_conn.reload.status).to eq("revoked")
      expect(fb_conn.monitored).to be false
    end

    it "does not revoke connections for other users" do
      other = create(:platform_connection, :facebook, business: business,
        credentials_blob: { "access_token" => "tok2", "fb_user_id" => "99999" }.to_json)

      signed = build_signed_request({ "user_id" => "12345", "algorithm" => "HMAC-SHA256" })

      post "/webhooks/meta/deauth", params: { signed_request: signed }

      expect(other.reload.status).to eq("active")
    end

    it "returns 400 for missing signed_request" do
      post "/webhooks/meta/deauth", params: {}

      expect(response).to have_http_status(:bad_request)
    end

    it "returns 400 for tampered signed_request" do
      signed = build_signed_request({ "user_id" => "12345" }, secret: "wrong_secret")

      post "/webhooks/meta/deauth", params: { signed_request: signed }

      expect(response).to have_http_status(:bad_request)
    end

    it "returns confirmation_code in JSON response" do
      signed = build_signed_request({ "user_id" => "12345", "algorithm" => "HMAC-SHA256" })

      post "/webhooks/meta/deauth", params: { signed_request: signed }

      body = JSON.parse(response.body)
      expect(body["confirmation_code"]).to eq("12345")
    end
  end
end
