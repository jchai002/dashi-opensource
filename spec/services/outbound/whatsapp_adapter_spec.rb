require "rails_helper"

RSpec.describe Outbound::WhatsappAdapter do
  let(:business) do
    create(:business,
      notification_channel: "whatsapp",
      notification_address: "+14155551234",
      whatsapp_number: "+14155551234",
      whatsapp_session_expires_at: 10.hours.from_now)
  end
  let(:conversation) { create(:conversation, business: business, platform: "facebook") }
  let(:message) { create(:message, :with_draft, conversation: conversation) }

  before do
    ENV["WHATSAPP_PHONE_NUMBER_ID"] = "12345"
    ENV["WHATSAPP_ACCESS_TOKEN"] = "test_token"
  end

  after do
    ENV.delete("WHATSAPP_PHONE_NUMBER_ID")
    ENV.delete("WHATSAPP_ACCESS_TOKEN")
  end

  describe "#send_draft" do
    it "sends a freeform text message when session is active" do
      stub = stub_request(:post, "https://graph.facebook.com/v21.0/12345/messages")
        .with(body: hash_including("type" => "text"))
        .to_return(status: 200, body: { messages: [{ id: "wamid.123" }] }.to_json,
                   headers: { "Content-Type" => "application/json" })

      described_class.new.send_draft(message)

      expect(stub).to have_been_requested
    end

    it "includes AI draft in the message body" do
      stub_request(:post, "https://graph.facebook.com/v21.0/12345/messages")
        .to_return(status: 200, body: { messages: [{ id: "wamid.123" }] }.to_json,
                   headers: { "Content-Type" => "application/json" })

      described_class.new.send_draft(message)

      expect(WebMock).to have_requested(:post, "https://graph.facebook.com/v21.0/12345/messages")
        .with { |req| JSON.parse(req.body).dig("text", "body").include?(message.ai_draft) }
    end

    it "sends a template message when session is expired" do
      business.update!(whatsapp_session_expires_at: 1.hour.ago)
      ENV["WHATSAPP_TEMPLATE_NAME"] = "draft_notification"

      stub = stub_request(:post, "https://graph.facebook.com/v21.0/12345/messages")
        .with(body: hash_including("type" => "template"))
        .to_return(status: 200, body: { messages: [{ id: "wamid.456" }] }.to_json,
                   headers: { "Content-Type" => "application/json" })

      described_class.new.send_draft(message)

      expect(stub).to have_been_requested

      ENV.delete("WHATSAPP_TEMPLATE_NAME")
    end

    it "raises on API error" do
      stub_request(:post, "https://graph.facebook.com/v21.0/12345/messages")
        .to_return(status: 400, body: { error: { message: "Invalid token" } }.to_json,
                   headers: { "Content-Type" => "application/json" })

      expect { described_class.new.send_draft(message) }
        .to raise_error(/WhatsApp Cloud API error/)
    end
  end

  describe "#send_text" do
    it "sends a plain text message" do
      stub = stub_request(:post, "https://graph.facebook.com/v21.0/12345/messages")
        .with(body: hash_including("type" => "text", "to" => "+14155551234"))
        .to_return(status: 200, body: { messages: [{ id: "wamid.789" }] }.to_json,
                   headers: { "Content-Type" => "application/json" })

      described_class.new.send_text(to: "+14155551234", body: "Hello")

      expect(stub).to have_been_requested
    end
  end
end
