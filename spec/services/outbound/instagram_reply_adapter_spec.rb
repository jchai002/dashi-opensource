# Verifies platform transport acknowledgements, rejection classification, and unchanged application state.
require "rails_helper"

RSpec.describe Outbound::InstagramReplyAdapter do
  let(:business) { create(:business, :with_instagram) }
  let(:conversation) { create(:conversation, business: business, platform: "instagram", customer_platform_id: "ig_user_456") }
  let(:message) { create(:message, :approved, conversation: conversation) }

  describe "#deliver_reply" do
    it "posts reply via Graph API using per-business token and leaves message status to the delivery job" do
      stub_request(:post, "https://graph.instagram.com/v22.0/me/messages")
        .with(
          body: {
            recipient: { id: "ig_user_456" },
            message: { text: message.ai_draft }
          },
          headers: { "Authorization" => "Bearer test_page_token" }
        )
        .to_return(status: 200, body: { message_id: "m_123" }.to_json)

      described_class.new.deliver_reply(message, text: message.owner_response.presence || message.ai_draft)

      expect(message.reload.status).to eq("approved")
    end

    it "uses owner_response when present" do
      message.update!(owner_response: "Custom reply from owner")

      stub_request(:post, "https://graph.instagram.com/v22.0/me/messages")
        .with(
          body: hash_including(message: { text: "Custom reply from owner" })
        )
        .to_return(status: 200, body: { message_id: "m_124" }.to_json)

      described_class.new.deliver_reply(message, text: message.owner_response.presence || message.ai_draft)

      expect(message.reload.status).to eq("approved")
    end

    it "raises on API failure" do
      stub_request(:post, "https://graph.instagram.com/v22.0/me/messages")
        .to_return(status: 400, body: { error: { message: "Bad request" } }.to_json)

      expect { described_class.new.deliver_reply(message, text: message.owner_response.presence || message.ai_draft) }
        .to raise_error(Outbound::DeliveryRejected)
    end

    it "revokes connection on 401 auth error and re-raises" do
      stub_request(:post, "https://graph.instagram.com/v22.0/me/messages")
        .to_return(status: 401, body: { error: { code: 190, message: "Invalid token" } }.to_json)

      ig_conn = business.instagram_connection

      expect { described_class.new.deliver_reply(message, text: message.owner_response.presence || message.ai_draft) }
        .to raise_error(Outbound::DeliveryRejected)

      expect(ig_conn.reload.status).to eq("revoked")
    end
  end

  describe "#deliver_reply" do
    it "sends the snapshot without changing message state" do
      stub_request(:post, "https://graph.instagram.com/v22.0/me/messages")
        .with(body: hash_including(message: { text: "saved confirmation" }))
        .to_return(status: 200, body: { message_id: "remote-123" }.to_json)
      expect(described_class.new.deliver_reply(message, text: "saved confirmation")).to eq("remote-123")
      expect(message.reload).to be_approved
    end

    it "allows retrying a definite rate-limit rejection" do
      stub_request(:post, "https://graph.instagram.com/v22.0/me/messages")
        .to_return(status: 429, body: { error: { message: "Rate limited" } }.to_json)
      expect { described_class.new.deliver_reply(message, text: "confirmation") }
        .to raise_error(Outbound::DeliveryRejected) { |error| expect(error.retryable).to be(true) }
    end

    it "leaves server failures ambiguous" do
      stub_request(:post, "https://graph.instagram.com/v22.0/me/messages")
        .to_return(status: 503, body: { error: { message: "Unknown outcome" } }.to_json)
      expect { described_class.new.deliver_reply(message, text: "confirmation") }
        .to raise_error(RuntimeError, /Instagram reply failed/)
    end
  end
end
