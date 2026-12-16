require "rails_helper"

RSpec.describe Inbound::FacebookAdapter do
  let(:business) { create(:business, :with_facebook) }
  let(:adapter) { described_class.new }

  let(:webhook_payload) do
    {
      "entry" => [{
        "messaging" => [{
          "sender" => { "id" => "user_123" },
          "message" => {
            "mid" => "mid_abc123",
            "text" => "What are your hours?"
          }
        }]
      }]
    }
  end

  before do
    # Stub Facebook profile lookup
    allow_any_instance_of(Koala::Facebook::API).to receive(:get_object)
      .and_return({ "first_name" => "John", "last_name" => "Doe" })
  end

  describe "#process" do
    it "creates a conversation" do
      expect { adapter.process(business, webhook_payload) }
        .to change(Conversation, :count).by(1)

      conv = Conversation.last
      expect(conv.platform).to eq("facebook")
      expect(conv.platform_conversation_id).to eq("user_123")
      expect(conv.customer_name).to eq("John Doe")
    end

    it "creates an inbound message" do
      expect { adapter.process(business, webhook_payload) }
        .to change(Message, :count).by(1)

      msg = Message.last
      expect(msg.direction).to eq("inbound")
      expect(msg.content).to eq("What are your hours?")
      expect(msg.platform_message_id).to eq("mid_abc123")
      expect(msg.status).to eq("unprocessed")
    end

    it "reuses existing conversation for same sender" do
      adapter.process(business, webhook_payload)
      adapter.process(business, webhook_payload.deep_dup.tap { |p|
        p["entry"][0]["messaging"][0]["message"]["mid"] = "mid_def456"
        p["entry"][0]["messaging"][0]["message"]["text"] = "Also, how much is a pedicure?"
      })

      expect(Conversation.count).to eq(1)
      expect(Message.count).to eq(2)
    end

    it "deduplicates messages by platform_message_id" do
      2.times { adapter.process(business, webhook_payload) }
      expect(Message.count).to eq(1)
    end

    it "skips events without a message (delivery receipts)" do
      payload = { "entry" => [{ "messaging" => [{ "sender" => { "id" => "123" }, "delivery" => {} }] }] }
      expect { adapter.process(business, payload) }.not_to change(Message, :count)
    end

    it "skips messages with blank text" do
      payload = webhook_payload.deep_dup
      payload["entry"][0]["messaging"][0]["message"]["text"] = ""
      expect { adapter.process(business, payload) }.not_to change(Message, :count)
    end
  end
end
