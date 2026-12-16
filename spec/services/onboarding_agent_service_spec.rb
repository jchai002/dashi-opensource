# Verifies the onboarding assistant's channel-specific routing behavior.
require "rails_helper"

RSpec.describe OnboardingAgentService do
  let(:business) { create(:business, onboarded_at: Time.current, knowledge_base: "## About\nA bakery") }
  let(:provider) { AI::Providers::MockProvider.new }
  let(:service) { described_class.new(provider: provider) }

  describe "#reply" do
    it "includes previous voice exchanges when replying to typed chat" do
      business.update!(onboarded_at: nil)
      create(:assistant_message, business: business, role: "user", channel: "voice", content: "We open at nine")
      create(:assistant_message, business: business, role: "assistant", channel: "voice", content: "And closing time?")
      expect(provider).to receive(:chat).with(hash_including(messages: include(
        { role: "user", content: "We open at nine" },
        { role: "assistant", content: "And closing time?" }
      ))).and_call_original
      service.reply(business, "Five")
    end
    it "keeps mobile messages on the onboarding/profile-building prompt even after web onboarding is complete" do
      expect(OperationsAgentService).not_to receive(:new)

      message = service.reply(business, "We added croissants", channel: "mobile")

      expect(message).to be_a(AssistantMessage)
      expect(message.channel).to eq("mobile")
      expect(business.assistant_messages.where(role: "user").last.content).to eq("We added croissants")
      expect(business.assistant_messages.where(role: "user").last.channel).to eq("mobile")
    end

    it "still routes completed web onboarding chats to the operational assistant" do
      agent = instance_double(OperationsAgentService)
      ai_message = create(:assistant_message, business: business, role: "assistant", content: "Updated.", channel: "web")

      allow(OperationsAgentService).to receive(:new).with(provider: provider).and_return(agent)
      allow(agent).to receive(:reply).with(business, "Update my hours", channel: "web").and_return(ai_message)

      expect(service.reply(business, "Update my hours", channel: "web")).to eq(ai_message)
      expect(agent).to have_received(:reply)
    end
  end

  describe "#build_system_prompt" do
    it "does not mention an I'm done step for mobile" do
      prompt = service.build_system_prompt(business, channel: "mobile")

      expect(prompt).to include("There is no \"I'm done\" step in mobile")
    end
  end
end
