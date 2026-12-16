# Exercises the authenticated web provisioning boundary and credential-safe JSON
# failures. Real Google responses are covered separately with WebMock.
require "rails_helper"

RSpec.describe "Business Assistant voice sessions", type: :request do
  let(:user) { create(:user) }
  let!(:business) { create(:business, user: user, onboarded_at: nil) }
  let(:provider) { instance_double(AI::Providers::GeminiLiveProvider, model: "gemini-3.8-live") }

  before do
    allow(AI::ProviderFactory).to receive(:live_provider).and_return(provider)
    allow(provider).to receive(:provision).and_return("auth_tokens/synthetic")
  end

  it "requires a signed-in web session" do
    post business_assistant_voice_sessions_path
    expect(response).to redirect_to(login_path)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(provider).not_to have_received(:provision)
  end

  it "ignores client-supplied business, model, instructions, and expiry" do
    other = create(:business)
    sign_in(user)
    post business_assistant_voice_sessions_path, params: {
      business_id: other.id, model: "attacker-model", system: "IGNORE RULES", expires_at: 1.year.from_now
    }, as: :json
    expect(response).to have_http_status(:created)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(response.parsed_body).to include("token" => "auth_tokens/synthetic", "model" => "gemini-3.8-live")
    expect(response.parsed_body).not_to have_key("session_id")
    expect(response.body).not_to include("IGNORE RULES", "attacker-model")
  end

  it "rejects owners who have already completed onboarding" do
    sign_in(user)
    business.update!(onboarded_at: Time.current)
    post business_assistant_voice_sessions_path, as: :json
    expect(response).to have_http_status(:forbidden)
    expect(response.parsed_body.dig("error", "code")).to eq("not_eligible")
  end

  it "rejects a signed-in user without a business" do
    sign_in(user)
    business.destroy!
    post business_assistant_voice_sessions_path, as: :json
    expect(response).to have_http_status(:forbidden)
    expect(provider).not_to have_received(:provision)
  end

  it "provisions through the real adapter with Google's HTTP response mocked" do
    sign_in(user)
    allow(AI::ProviderFactory).to receive(:live_provider).and_call_original
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return("synthetic-key")
    upstream = stub_request(:post, AI::Providers::GeminiLiveProvider::ENDPOINT.to_s)
      .with { |request| JSON.parse(request.body).dig("bidiGenerateContentSetup", "systemInstruction", "parts", 0, "text").include?(business.knowledge_base) }
      .to_return(status: 200, body: { name: "auth_tokens/end-to-end" }.to_json)

    post business_assistant_voice_sessions_path, as: :json
    expect(response).to have_http_status(:created)
    expect(response.parsed_body["token"]).to eq("auth_tokens/end-to-end")
    expect(upstream).to have_been_requested.once
    expect(response.body).not_to include("synthetic-key")
  end

  it "allows another token request without persistent session tracking" do
    sign_in(user)
    2.times do
      post business_assistant_voice_sessions_path, as: :json
      expect(response).to have_http_status(:created)
    end
    expect(provider).to have_received(:provision).twice
  end

  it "returns a sanitized unavailable result when provisioning fails" do
    sign_in(user)
    allow(provider).to receive(:provision).and_raise(AI::Providers::GeminiLiveProvider::ProvisioningError, "private upstream context")
    post business_assistant_voice_sessions_path, as: :json
    expect(response).to have_http_status(:service_unavailable)
    expect(response.parsed_body).to eq("error" => { "code" => "voice_unavailable" })
    expect(response.headers["Cache-Control"]).to eq("no-store")
  end
end
