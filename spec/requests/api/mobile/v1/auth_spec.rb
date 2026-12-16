# Exercises the mobile API bearer-token authentication boundary.
require "rails_helper"

RSpec.describe "Api::Mobile::V1 authentication", type: :request do
  let(:user) { create(:user) }
  let!(:business) { create(:business, user: user) }

  describe "GET /api/mobile/v1/status" do
    it "rejects missing bearer tokens" do
      get "/api/mobile/v1/status", as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(json_body.dig("error", "code")).to eq("unauthorized")
    end

    it "rejects invalid bearer tokens" do
      get "/api/mobile/v1/status",
        headers: auth_headers("not-a-real-token"),
        as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(json_body.dig("error", "code")).to eq("unauthorized")
    end

    it "rejects revoked bearer tokens" do
      session, raw_token = MobileSession.generate_for!(user: user)
      session.revoke!

      get "/api/mobile/v1/status",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(json_body.dig("error", "code")).to eq("unauthorized")
    end

    it "returns the authenticated user and business for valid bearer tokens" do
      session, raw_token = MobileSession.generate_for!(user: user)
      session.update!(last_used_at: 1.day.ago)

      get "/api/mobile/v1/status",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body.dig("user", "id")).to eq(user.id)
      expect(json_body.dig("user", "email")).to eq(user.email)
      expect(json_body.dig("business", "id")).to eq(business.id)
      expect(json_body.dig("business", "name")).to eq(business.name)
      expect(session.reload.last_used_at).to be > 1.hour.ago
    end

    it "allows authenticated mobile users who have not created a business yet" do
      business.destroy!
      _session, raw_token = MobileSession.generate_for!(user: user)

      get "/api/mobile/v1/status",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body.dig("user", "id")).to eq(user.id)
      expect(json_body["business"]).to be_nil
    end
  end

  def auth_headers(raw_token)
    { "Authorization" => "Bearer #{raw_token}" }
  end

  def json_body
    JSON.parse(response.body)
  end
end
