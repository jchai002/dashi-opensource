# Checks the real REST token wire format and ensures upstream secrets cannot
# escape through provisioning errors. All Google requests are mocked.
require "rails_helper"

RSpec.describe AI::Providers::GeminiLiveProvider do
  subject(:provider) { described_class.new }

  let(:setup) do
    { model: "models/gemini-3.8-live", generationConfig: { responseModalities: ["AUDIO"] },
      systemInstruction: { parts: [{ text: "Synthetic onboarding instructions" }] } }
  end
  let(:expires_at) { 5.minutes.from_now }
  let(:new_session_expires_at) { 1.minute.from_now }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return("synthetic-google-key")
  end

  def provision
    provider.provision(setup: setup, expires_at: expires_at, new_session_expires_at: new_session_expires_at)
  end

  it "locks the entire setup with one use and bounded lifetimes, without putting the key in the URL" do
    request = stub_request(:post, described_class::ENDPOINT.to_s).with(
      headers: { "x-goog-api-key" => "synthetic-google-key", "Content-Type" => "application/json" },
      body: {
        uses: 1, expireTime: expires_at.iso8601, newSessionExpireTime: new_session_expires_at.iso8601,
        bidiGenerateContentSetup: setup
      }.to_json
    ).to_return(status: 200, body: { name: "auth_tokens/synthetic-token" }.to_json)

    expect(provision).to eq("auth_tokens/synthetic-token")
    expect(request).to have_been_requested.once
  end

  it "does not contact Google when the key is missing" do
    allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return(nil)
    expect { provision }.to raise_error(described_class::ProvisioningError, "Gemini Live is not configured")
    expect(WebMock).not_to have_requested(:post, described_class::ENDPOINT.to_s)
  end

  it "sanitizes Google failures even when the body echoes secrets or business context" do
    stub_request(:post, described_class::ENDPOINT.to_s)
      .to_return(status: 400, body: "synthetic-google-key PRIVATE BUSINESS CONTEXT")
    expect { provision }.to raise_error(described_class::ProvisioningError, "Gemini Live provisioning failed (HTTP 400)")
  end

  ["not json", "null", "[]", '{}', '{"name":"unexpected"}', '{"name":42}'].each do |body|
    it "rejects malformed token response #{body.inspect}" do
      stub_request(:post, described_class::ENDPOINT.to_s).to_return(status: 200, body: body)
      expect { provision }.to raise_error(described_class::ProvisioningError, "Invalid Gemini Live token response")
    end
  end

  it "sanitizes timeouts and does not automatically retry credential creation" do
    request = stub_request(:post, described_class::ENDPOINT.to_s).to_timeout
    expect { provision }.to raise_error(described_class::ProvisioningError, "Gemini Live provisioning unavailable")
    expect(request).to have_been_requested.once
  end
end
