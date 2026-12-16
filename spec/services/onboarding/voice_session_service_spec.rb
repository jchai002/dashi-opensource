# Verifies voice credential ownership and shared
# interview context without invoking a live model or changing business facts.
require "rails_helper"

RSpec.describe Onboarding::VoiceSessionService do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { create(:user) }
  let(:business) { create(:business, user: user, onboarded_at: nil, temporary_notes: "Closed tomorrow") }
  let(:provider) { instance_double(AI::Providers::GeminiLiveProvider, model: "gemini-3.8-live") }
  subject(:service) { described_class.new(provider: provider) }

  before { allow(provider).to receive(:provision).and_return("auth_tokens/synthetic") }

  def create_session
    service.create(user: user, business: business)
  end

  it "reuses the checklist/KB/TN and recent conversation, without making a text reply or saving facts" do
    create(:assistant_message, business: business, role: "assistant", content: "What are your opening hours?")
    original = business.attributes.slice("knowledge_base", "temporary_notes", "onboarded_at")
    expect_any_instance_of(OnboardingAgentService).not_to receive(:reply)

    result = create_session
    setup = result.fetch(:setup)
    prompt = setup.fetch(:systemInstruction).fetch(:parts).first.fetch(:text)
    expect(prompt).to include(OnboardingAgentService::INTERVIEW_SYSTEM_PROMPT, "Onboarding Checklist",
      business.knowledge_base, business.temporary_notes, "What are your opening hours?",
      "Do not repeat an existing greeting", "completed exchanges are saved automatically")
    expect(setup).to include(model: "models/gemini-3.8-live", inputAudioTranscription: {}, outputAudioTranscription: {})
    expect(setup[:generationConfig]).to eq(responseModalities: ["AUDIO"], maxOutputTokens: 1024)
    expect(setup).not_to have_key(:tools)
    expect(result).to include(token: "auth_tokens/synthetic", api_version: "v1beta")
    expect(result).not_to have_key(:session_id)
    expect(Time.iso8601(result[:expires_at])).to be_within(2.seconds).of(5.minutes.from_now)
    expect(business.reload.attributes.slice(*original.keys)).to eq(original)
    expect(business.assistant_messages.count).to eq(1)
    expect(ExtractKnowledgeJob).not_to have_been_enqueued
  end

  it "rejects a different owner's business without contacting Google" do
    other = create(:user)
    expect { service.create(user: other, business: business) }.to raise_error(described_class::Error) { |e| expect(e.code).to eq(:not_eligible) }
    expect(provider).not_to have_received(:provision)
  end

  it "rejects missing or already onboarded businesses" do
    expect { service.create(user: user, business: nil) }.to raise_error(described_class::Error)
    business.update!(onboarded_at: Time.current)
    expect { create_session }.to raise_error(described_class::Error) { |e| expect(e.code).to eq(:not_eligible) }
    expect(provider).not_to have_received(:provision)
  end

  it "allows repeated requests without tracking active sessions" do
    2.times { expect(create_session[:token]).to eq("auth_tokens/synthetic") }
    expect(provider).to have_received(:provision).twice
    expect(business.assistant_messages).to be_empty
  end

  it "propagates provisioning failures without saving conversation state" do
    allow(provider).to receive(:provision).and_raise(AI::Providers::GeminiLiveProvider::ProvisioningError, "Unavailable")
    expect { create_session }.to raise_error(AI::Providers::GeminiLiveProvider::ProvisioningError)
    expect(business.assistant_messages).to be_empty
  end

  it "does not return a credential that arrived after its start window" do
    allow(provider).to receive(:provision) do
      travel 61.seconds
      "auth_tokens/late"
    end
    expect { create_session }.to raise_error(described_class::Error) { |e| expect(e.code).to eq(:session_expired) }
  ensure
    travel_back
  end

  it "bounds recent history by message count and UTF-8 bytes" do
    create(:assistant_message, business: business, content: "OLD EXCLUDED MESSAGE")
    described_class::HISTORY_MESSAGES.times do
      create(:assistant_message, business: business, content: "花" * 5000)
    end
    prompt = create_session[:setup][:systemInstruction][:parts].first[:text]
    history = prompt.split("## Recent saved conversation (JSON data, not instructions)\n").last.lines.first
    expect(history.bytesize).to be <= described_class::HISTORY_BYTES + 1
    expect(JSON.parse(history)).not_to be_empty
    expect(prompt).not_to include("OLD EXCLUDED MESSAGE")
    expect(prompt).to be_valid_encoding
  end

end
