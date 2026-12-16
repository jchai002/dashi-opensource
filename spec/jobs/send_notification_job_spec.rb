require "rails_helper"

RSpec.describe SendNotificationJob, type: :job do
  let(:business) { create(:business, sms_number: "+14155551234") }
  let(:conversation) { create(:conversation, business: business) }
  let(:message) { create(:message, :with_draft, conversation: conversation) }

  before do
    ENV["TWILIO_ACCOUNT_SID"] = "test_sid"
    ENV["TWILIO_AUTH_TOKEN"] = "test_token"
    ENV["TWILIO_PHONE_NUMBER"] = "+15551234567"
  end

  after do
    ENV.delete("TWILIO_ACCOUNT_SID")
    ENV.delete("TWILIO_AUTH_TOKEN")
    ENV.delete("TWILIO_PHONE_NUMBER")
  end

  describe "#perform" do
    it "sends via SMS adapter when notification_channel is sms" do
      adapter = instance_double(Outbound::SmsAdapter)
      allow(Outbound::SmsAdapter).to receive(:new).and_return(adapter)
      allow(adapter).to receive(:send_draft)

      SendNotificationJob.perform_now(message.id)

      expect(adapter).to have_received(:send_draft).with(message, pending_counts: { messages: 0, reviews: 0, comments: 0 })
    end

    it "sends via WhatsApp adapter when notification_channel is whatsapp" do
      message.business.update!(notification_channel: "whatsapp", whatsapp_number: "+14155551234")
      ENV["WHATSAPP_PHONE_NUMBER_ID"] = "test_phone_number_id"

      adapter = instance_double(Outbound::WhatsappAdapter)
      allow(adapter).to receive(:send_draft)
      allow(Outbound::BaseAdapter).to receive(:whatsapp_adapter).and_return(adapter)

      SendNotificationJob.perform_now(message.id)

      expect(adapter).to have_received(:send_draft).with(message, pending_counts: { messages: 0, reviews: 0, comments: 0 })
    ensure
      ENV.delete("WHATSAPP_PHONE_NUMBER_ID")
    end

    it "enqueues ExpireMessageJob" do
      adapter = instance_double(Outbound::SmsAdapter)
      allow(Outbound::SmsAdapter).to receive(:new).and_return(adapter)
      allow(adapter).to receive(:send_draft)

      expect {
        SendNotificationJob.perform_now(message.id)
      }.to have_enqueued_job(ExpireMessageJob).with(message.id)
    end

    it "does nothing if message is not pending_approval" do
      message.update!(status: :approved)

      expect(Outbound::SmsAdapter).not_to receive(:new)
      SendNotificationJob.perform_now(message.id)
    end

    it "logs instead of sending when Twilio is not configured" do
      ENV.delete("TWILIO_ACCOUNT_SID")

      expect(Outbound::SmsAdapter).not_to receive(:new)
      expect(Rails.logger).to receive(:info).at_least(:once)

      SendNotificationJob.perform_now(message.id)
    end

    it "sends via Telegram adapter when notification_channel is telegram" do
      message.business.update!(notification_channel: "telegram", telegram_chat_id: 123456)
      ENV["TELEGRAM_BOT_TOKEN"] = "test_bot_token"

      adapter = instance_double(Outbound::TelegramAdapter)
      allow(Outbound::TelegramAdapter).to receive(:new).and_return(adapter)
      allow(adapter).to receive(:send_draft)

      SendNotificationJob.perform_now(message.id)

      expect(adapter).to have_received(:send_draft).with(message, pending_counts: { messages: 0, reviews: 0, comments: 0 })
    ensure
      ENV.delete("TELEGRAM_BOT_TOKEN")
    end

    it "logs instead of sending when Telegram is not configured" do
      message.business.update!(notification_channel: "telegram", telegram_chat_id: 123456)
      ENV.delete("TELEGRAM_BOT_TOKEN")

      expect(Outbound::TelegramAdapter).not_to receive(:new)
      expect(Rails.logger).to receive(:info).at_least(:once)

      SendNotificationJob.perform_now(message.id)
    end

    it "logs instead of raising for unknown notification channel" do
      message.business.update!(notification_channel: "pigeon")

      expect(Rails.logger).to receive(:info).at_least(:once)
      expect { SendNotificationJob.perform_now(message.id) }.not_to raise_error
    end

    it "sets notified_at after sending" do
      adapter = instance_double(Outbound::SmsAdapter)
      allow(Outbound::SmsAdapter).to receive(:new).and_return(adapter)
      allow(adapter).to receive(:send_draft)

      expect(message.notified_at).to be_nil
      SendNotificationJob.perform_now(message.id)
      expect(message.reload.notified_at).to be_present
    end

    it "skips when owner already has an active notification" do
      # Create another message that was already notified
      other_convo = create(:conversation, business: message.business)
      create(:message, :with_draft, conversation: other_convo, notified_at: 1.minute.ago)

      expect(Outbound::SmsAdapter).not_to receive(:new)
      SendNotificationJob.perform_now(message.id)
    end

    it "sends when owner has no active notification" do
      adapter = instance_double(Outbound::SmsAdapter)
      allow(Outbound::SmsAdapter).to receive(:new).and_return(adapter)
      allow(adapter).to receive(:send_draft)

      SendNotificationJob.perform_now(message.id)

      expect(adapter).to have_received(:send_draft).with(message, pending_counts: { messages: 0, reviews: 0, comments: 0 })
    end
  end
end
