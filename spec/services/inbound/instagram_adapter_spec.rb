require "rails_helper"

RSpec.describe Inbound::InstagramAdapter do
  let(:business) { create(:business, :with_instagram) }
  let(:adapter) { described_class.new }

  let(:webhook_payload) do
    {
      "entry" => [{
        "messaging" => [{
          "sender" => { "id" => "ig_user_123" },
          "message" => {
            "mid" => "mid_ig_abc",
            "text" => "Are you open today?"
          }
        }]
      }]
    }
  end

  before do
    allow_any_instance_of(Koala::Facebook::API).to receive(:get_object)
      .and_return({ "name" => "Jane Doe", "username" => "janedoe" })
  end

  describe "#process" do
    it "creates a conversation with instagram platform" do
      expect { adapter.process(business, webhook_payload) }
        .to change(Conversation, :count).by(1)

      conv = Conversation.last
      expect(conv.platform).to eq("instagram")
      expect(conv.platform_conversation_id).to eq("ig_user_123")
      expect(conv.customer_name).to eq("Jane Doe")
    end

    it "creates an inbound message" do
      expect { adapter.process(business, webhook_payload) }
        .to change(Message, :count).by(1)

      msg = Message.last
      expect(msg.direction).to eq("inbound")
      expect(msg.content).to eq("Are you open today?")
      expect(msg.platform_message_id).to eq("mid_ig_abc")
      expect(msg.status).to eq("unprocessed")
    end

    it "reuses existing conversation for same sender" do
      adapter.process(business, webhook_payload)
      adapter.process(business, webhook_payload.deep_dup.tap { |p|
        p["entry"][0]["messaging"][0]["message"]["mid"] = "mid_ig_def"
        p["entry"][0]["messaging"][0]["message"]["text"] = "What time do you close?"
      })

      expect(Conversation.count).to eq(1)
      expect(Message.count).to eq(2)
    end

    it "deduplicates messages by platform_message_id" do
      2.times { adapter.process(business, webhook_payload) }
      expect(Message.count).to eq(1)
    end

    it "skips echo messages" do
      payload = webhook_payload.deep_dup
      payload["entry"][0]["messaging"][0]["message"]["is_echo"] = true
      expect { adapter.process(business, payload) }.not_to change(Message, :count)
    end

    it "skips events without a message" do
      payload = { "entry" => [{ "messaging" => [{ "sender" => { "id" => "123" }, "delivery" => {} }] }] }
      expect { adapter.process(business, payload) }.not_to change(Message, :count)
    end

    it "skips messages with blank text" do
      payload = webhook_payload.deep_dup
      payload["entry"][0]["messaging"][0]["message"]["text"] = ""
      expect { adapter.process(business, payload) }.not_to change(Message, :count)
    end

    it "defaults customer name to Customer on API failure" do
      allow_any_instance_of(Koala::Facebook::API).to receive(:get_object)
        .and_raise(Koala::Facebook::ClientError.new(400, "error"))

      adapter.process(business, webhook_payload)
      expect(Conversation.last.customer_name).to eq("Customer #09f7")
    end
  end
end
