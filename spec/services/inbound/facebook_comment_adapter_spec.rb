require "rails_helper"

RSpec.describe Inbound::FacebookCommentAdapter do
  let(:business) { create(:business, :with_facebook) }
  let(:page_id) { business.monitored_facebook_connection.platform_asset_id }
  let(:adapter) { described_class.new }

  let(:comment_payload) do
    {
      "object" => "page",
      "entry" => [{
        "id" => page_id,
        "changes" => [{
          "field" => "feed",
          "value" => {
            "item" => "comment",
            "verb" => "add",
            "comment_id" => "123_456",
            "post_id" => "123_000",
            "from" => { "id" => "user_789", "name" => "Jane Doe" },
            "message" => "Love this!",
            "created_time" => 1234567890
          }
        }]
      }]
    }
  end

  it "creates a comment conversation and message" do
    messages = adapter.process(business, comment_payload)

    expect(messages.length).to eq(1)
    message = messages.first
    expect(message.content).to eq("Love this!")
    expect(message.status).to eq("unprocessed")
    expect(message.parent_platform_id).to eq("123_456")

    conversation = message.conversation
    expect(conversation.conversation_type).to eq("comment")
    expect(conversation.platform).to eq("facebook")
    expect(conversation.platform_conversation_id).to eq("123_456")
    expect(conversation.post_platform_id).to eq("123_000")
    expect(conversation.customer_name).to eq("Jane Doe")
  end

  it "ignores self-comments from the page" do
    comment_payload["entry"][0]["changes"][0]["value"]["from"]["id"] = page_id
    messages = adapter.process(business, comment_payload)
    expect(messages).to be_empty
  end

  it "is idempotent for duplicate webhooks" do
    adapter.process(business, comment_payload)
    messages = adapter.process(business, comment_payload)
    expect(messages).to be_empty # Already exists, not pending_draft
    expect(Conversation.count).to eq(1)
    expect(Message.count).to eq(1)
  end

  it "ignores non-comment feed events" do
    comment_payload["entry"][0]["changes"][0]["value"]["item"] = "post"
    messages = adapter.process(business, comment_payload)
    expect(messages).to be_empty
  end

  it "ignores blank comment text" do
    comment_payload["entry"][0]["changes"][0]["value"]["message"] = ""
    messages = adapter.process(business, comment_payload)
    expect(messages).to be_empty
  end
end
