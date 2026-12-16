# Verifies platform transport acknowledgements, rejection classification, and unchanged application state.
require "rails_helper"

RSpec.describe Outbound::FacebookReplyAdapter do
  let(:business) { create(:business, :with_facebook) }
  let(:conversation) { create(:conversation, business: business, customer_platform_id: "cust_123") }
  let(:message) { create(:message, :approved, conversation: conversation) }

  describe "#deliver_reply" do
    it "posts reply to Facebook and leaves message status to the delivery job" do
      graph = instance_double(Koala::Facebook::API)
      allow(Koala::Facebook::API).to receive(:new).with("test_page_token").and_return(graph)
      allow(graph).to receive(:put_connections)

      described_class.new.deliver_reply(message, text: message.owner_response.presence || message.ai_draft)

      expect(graph).to have_received(:put_connections).with(
        "me",
        "messages",
        {
          recipient: { id: "cust_123" },
          message: { text: message.ai_draft }
        }
      )
      expect(message.reload.status).to eq("approved")
    end

    it "revokes connection on authentication error and re-raises" do
      graph = instance_double(Koala::Facebook::API)
      allow(Koala::Facebook::API).to receive(:new).and_return(graph)
      allow(graph).to receive(:put_connections)
        .and_raise(Koala::Facebook::AuthenticationError.new(401, "Invalid token"))

      fb_conn = business.monitored_facebook_connection

      expect { described_class.new.deliver_reply(message, text: message.owner_response.presence || message.ai_draft) }
        .to raise_error(Outbound::DeliveryRejected)

      expect(fb_conn.reload.status).to eq("revoked")
    end
  end

  describe "#deliver_reply" do
    let(:graph) { instance_double(Koala::Facebook::API) }

    before { allow(Koala::Facebook::API).to receive(:new).and_return(graph) }

    it "sends the frozen text and returns acceptance without updating the message" do
      allow(graph).to receive(:put_connections).and_return({ "message_id" => "remote-123" })
      expect(described_class.new.deliver_reply(message, text: "saved confirmation")).to eq("remote-123")
      expect(graph).to have_received(:put_connections).with("me", "messages",
        recipient: { id: "cust_123" }, message: { text: "saved confirmation" })
      expect(message.reload).to be_approved
    end

    it "identifies an explicit API rejection" do
      allow(graph).to receive(:put_connections).and_raise(Koala::Facebook::APIError.new(400, "Bad request"))
      expect { described_class.new.deliver_reply(message, text: "confirmation") }.to raise_error(Outbound::DeliveryRejected)
    end

    it "does not label server errors or timeouts as definitely unsent" do
      allow(graph).to receive(:put_connections).and_raise(Koala::Facebook::APIError.new(500, "Unknown"))
      expect { described_class.new.deliver_reply(message, text: "confirmation") }.to raise_error(Koala::Facebook::APIError)
    end
  end
end
