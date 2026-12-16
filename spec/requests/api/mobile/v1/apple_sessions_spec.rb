# Exercises native Sign in with Apple login for the mobile API.
require "rails_helper"

RSpec.describe "Api::Mobile::V1 Apple sessions", type: :request do
  let(:claims) { { "sub" => "apple-user-123", "email" => "Owner@Example.com" } }
  let(:verifier) { instance_double(Mobile::AppleIdentityTokenVerifier, verify!: claims) }

  before do
    allow(Mobile::AppleIdentityTokenVerifier).to receive(:new).and_return(verifier)
  end

  it "creates an Apple user and returns a mobile bearer token" do
    post "/api/mobile/v1/login/apple",
      params: {
        identity_token: "valid.apple.token",
        device_name: "iPhone",
        full_name: { given_name: "Ada", family_name: "Owner" }
      },
      as: :json

    expect(response).to have_http_status(:ok)
    expect(json_body["token"]).to be_present
    expect(json_body.dig("profile", "user", "provider")).to eq("apple")
    expect(json_body.dig("profile", "user", "email")).to eq("owner@example.com")

    user = User.find_by!(provider: "apple", uid: "apple-user-123")
    expect(user.name).to eq("Ada Owner")
    expect(user).to be_confirmed
    expect(user.business).to have_attributes(
      name: "Ada Owner",
      owner_name: "Ada Owner",
      notification_address: "owner@example.com"
    )
    expect(user.mobile_sessions.last.device_name).to eq("iPhone")
  end

  it "reuses an existing Apple user when Apple omits email on later sign-ins" do
    user = create(:user, provider: "apple", uid: "apple-user-123", email: "owner@example.com")
    allow(verifier).to receive(:verify!).and_return({ "sub" => "apple-user-123" })

    post "/api/mobile/v1/login/apple",
      params: { identity_token: "valid.apple.token" },
      as: :json

    expect(response).to have_http_status(:ok)
    expect(json_body.dig("profile", "user", "id")).to eq(user.id)
  end

  it "links an existing email account by email" do
    user = create(:user, :email_provider, email: "owner@example.com", uid: "owner@example.com")
    create(:business, user: user)

    post "/api/mobile/v1/login/apple",
      params: { identity_token: "valid.apple.token" },
      as: :json

    expect(response).to have_http_status(:ok)
    expect(user.reload.provider).to eq("apple")
    expect(user.uid).to eq("apple-user-123")
    expect(json_body.dig("profile", "business", "id")).to eq(user.business.id)
  end

  it "rejects invalid Apple identity tokens" do
    allow(verifier).to receive(:verify!).and_raise(Mobile::AppleIdentityTokenVerifier::VerificationError)

    post "/api/mobile/v1/login/apple",
      params: { identity_token: "bad.token" },
      as: :json

    expect(response).to have_http_status(:unauthorized)
    expect(json_body.dig("error", "code")).to eq("apple_login_failed")
  end

  it "requires an email for first-time Apple users" do
    allow(verifier).to receive(:verify!).and_return({ "sub" => "apple-user-123" })

    post "/api/mobile/v1/login/apple",
      params: { identity_token: "valid.apple.token" },
      as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(json_body.dig("error", "code")).to eq("apple_email_missing")
  end

  def json_body
    JSON.parse(response.body)
  end
end
