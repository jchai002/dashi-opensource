# Verifies the authenticated mobile profile endpoint and response contract.
require "rails_helper"

RSpec.describe "Api::Mobile::V1 profile", type: :request do
  describe "GET /api/mobile/v1/profile" do
    it "returns user, business, onboarding state, and feature flags" do
      user = create(:user, :email_provider, confirmed_at: Time.current)
      business = create(:business, user: user)
      _session, raw_token = MobileSession.generate_for!(user: user)

      get "/api/mobile/v1/profile",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body.dig("user", "id")).to eq(user.id)
      expect(json_body.dig("user", "confirmed")).to be true
      expect(json_body.dig("business", "id")).to eq(business.id)
      expect(json_body.dig("business", "content_onboarding_complete")).to be true
      expect(json_body.dig("onboarding", "next_step")).to eq("ready")
      expect(json_body.dig("feature_flags", "ai_post_generation")).to be true
      expect(json_body.dig("feature_flags", "direct_publishing")).to be false
    end

    it "returns create-business onboarding state when the account has no business" do
      user = create(:user, :email_provider, confirmed_at: Time.current)
      _session, raw_token = MobileSession.generate_for!(user: user)

      get "/api/mobile/v1/profile",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body["business"]).to be_nil
      expect(json_body.dig("onboarding", "business_created")).to be false
      expect(json_body.dig("onboarding", "content_complete")).to be false
      expect(json_body.dig("onboarding", "next_step")).to eq("create_business")
    end

    it "uses the shared mobile unauthorized response" do
      get "/api/mobile/v1/profile", as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(json_body.dig("error", "code")).to eq("unauthorized")
    end
  end

  def auth_headers(raw_token)
    { "Authorization" => "Bearer #{raw_token}" }
  end

  def json_body
    JSON.parse(response.body)
  end
end
