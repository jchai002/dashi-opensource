# Verifies centralized model selection and API-key fallbacks without live calls.
require "rails_helper"

RSpec.describe AI::ProviderFactory do
  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return("test-key")
    allow(ENV).to receive(:[]).with("ANTHROPIC_API_KEY").and_return(nil)
  end

  it "uses Flash Lite for general calls with Flash as its capacity fallback" do
    provider = described_class.default_provider

    expect(provider).to be_a(AI::Providers::GeminiProvider)
    expect(provider.model).to eq("gemini-3.5-flash-lite")
    expect(provider.fallback_model).to eq("gemini-3.8-flash")
  end

  it "uses the stronger Flash model for customer DMs with Flash Lite as fallback" do
    provider = described_class.dm_provider

    expect(provider.model).to eq("gemini-3.8-flash")
    expect(provider.fallback_model).to eq("gemini-3.5-flash-lite")
  end

  it "uses Flash Lite without a reasoning-heavy fallback for fast classification" do
    provider = described_class.fast_provider

    expect(provider.model).to eq("gemini-3.5-flash-lite")
    expect(provider.fallback_model).to be_nil
  end

  it "honors an explicit model override" do
    provider = described_class.default_provider(model: "gemini-3.8-flash")

    expect(provider.model).to eq("gemini-3.8-flash")
    expect(provider.fallback_model).to eq("gemini-3.5-flash-lite")
  end

  it "uses the stronger audio model without falling back to Flash Lite" do
    provider = described_class.audio_provider

    expect(provider.model).to eq("gemini-3.8-flash")
    expect(provider.fallback_model).to be_nil
  end

  it "falls back to Claude when only its API key is configured" do
    allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return(nil)
    allow(ENV).to receive(:[]).with("ANTHROPIC_API_KEY").and_return("test-key")
    allow(ENV).to receive(:fetch).with("ANTHROPIC_API_KEY").and_return("test-key")

    expect(described_class.default_provider).to be_a(AI::Providers::ClaudeProvider)
    expect(described_class.fast_provider).to be_a(AI::Providers::ClaudeProvider)
    expect(described_class.dm_provider).to be_a(AI::Providers::ClaudeProvider)
  end

  it "uses the mock provider when neither API key is configured" do
    allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return(nil)

    expect(described_class.default_provider).to be_a(AI::Providers::MockProvider)
    expect(described_class.fast_provider).to be_a(AI::Providers::MockProvider)
    expect(described_class.dm_provider).to be_a(AI::Providers::MockProvider)
  end
end
