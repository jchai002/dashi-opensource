require "rails_helper"

RSpec.describe Outbound::TelegramAdapter do
  let(:business) { create(:business, telegram_chat_id: 123456789, preferred_language: "en") }
  let(:conversation) { create(:conversation, business: business) }
  let(:message) { create(:message, :with_draft, conversation: conversation) }

  before do
    ENV["TELEGRAM_BOT_TOKEN"] = "test_bot_token"
  end

  after do
    ENV.delete("TELEGRAM_BOT_TOKEN")
  end

  describe "#send_draft" do
    it "sends a message to the Telegram API with inline keyboard" do
      stub = stub_request(:post, "https://api.telegram.org/bottest_bot_token/sendMessage")
        .to_return(status: 200, body: { ok: true, result: {} }.to_json)

      adapter = described_class.new
      adapter.send_draft(message, pending_counts: { messages: 0, reviews: 0 })

      expect(stub).to have_been_requested
      expect(WebMock).to have_requested(:post, "https://api.telegram.org/bottest_bot_token/sendMessage")
        .with { |req|
          body = URI.decode_www_form(req.body).to_h
          body["chat_id"] == "123456789" &&
            body["text"].include?(conversation.customer_name) &&
            body["reply_markup"].include?("approve:#{message.id}") &&
            body["reply_markup"].include?("reject:#{message.id}")
        }
    end

    it "raises when business has no telegram_chat_id" do
      business.update!(telegram_chat_id: nil)

      adapter = described_class.new
      expect { adapter.send_draft(message) }
        .to raise_error(/no Telegram chat_id/)
    end

    it "raises on Telegram API error" do
      stub_request(:post, "https://api.telegram.org/bottest_bot_token/sendMessage")
        .to_return(status: 403, body: { ok: false, error_code: 403, description: "Forbidden: bot was blocked" }.to_json)

      adapter = described_class.new
      expect { adapter.send_draft(message) }
        .to raise_error(/Telegram API error/)
    end
  end

  describe "#send_text" do
    it "sends a plain text message" do
      stub = stub_request(:post, "https://api.telegram.org/bottest_bot_token/sendMessage")
        .to_return(status: 200, body: { ok: true, result: {} }.to_json)

      adapter = described_class.new
      adapter.send_text(chat_id: 123456789, text: "Hello!")

      expect(stub).to have_been_requested
    end
  end
end
