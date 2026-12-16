require "rails_helper"

RSpec.describe Outbound::SmsAdapter do
  let(:business) { create(:business, notification_address: "+14155551234", sms_number: "+14155551234") }
  let(:conversation) { create(:conversation, business: business, platform: "facebook") }
  let(:message) { create(:message, :with_draft, conversation: conversation) }

  let(:twilio_messages) { double("messages") }
  let(:twilio_client) { double("client", messages: twilio_messages) }

  before do
    ENV["TWILIO_PHONE_NUMBER"] = "+15551234567"
  end

  after do
    ENV.delete("TWILIO_PHONE_NUMBER")
  end

  describe "#send_draft" do
    it "sends SMS with draft to business owner" do
      allow(twilio_messages).to receive(:create)

      described_class.new(client: twilio_client).send_draft(message)

      expect(twilio_messages).to have_received(:create).with(
        hash_including(
          from: "+15551234567",
          to: "+14155551234"
        )
      )
    end

    it "includes customer messages and AI draft in the body" do
      allow(twilio_messages).to receive(:create)

      described_class.new(client: twilio_client).send_draft(message)

      expect(twilio_messages).to have_received(:create) do |args|
        expect(args[:body]).to include(message.ai_draft)
      end
    end
  end
end
