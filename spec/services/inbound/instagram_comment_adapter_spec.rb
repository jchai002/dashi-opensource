require "rails_helper"

RSpec.describe Inbound::InstagramCommentAdapter do
  let(:business) { create(:business, :with_instagram) }
  let(:ig_user_id) { business.instagram_connection.platform_asset_id }
  let(:adapter) { described_class.new }

  let(:comment_payload) do
    {
      "object" => "instagram",
      "entry" => [{
        "id" => ig_user_id,
        "changes" => [{
          "field" => "comments",
          "value" => {
            "id" => "ig_comment_123",
            "text" => "Amazing photo!",
            "from" => { "id" => "ig_user_456", "username" => "janedoe" },
            "media" => { "id" => "ig_media_789" }
          }
        }]
      }]
    }
  end

  it "creates a comment conversation and message" do
    messages = adapter.process(business, comment_payload)

    expect(messages.length).to eq(1)
    message = messages.first
    expect(message.content).to eq("Amazing photo!")
    expect(message.status).to eq("unprocessed")
    expect(message.parent_platform_id).to eq("ig_comment_123")

    conversation = message.conversation
    expect(conversation.conversation_type).to eq("comment")
    expect(conversation.platform).to eq("instagram")
    expect(conversation.platform_conversation_id).to eq("ig_comment_123")
    expect(conversation.post_platform_id).to eq("ig_media_789")
    expect(conversation.customer_name).to eq("janedoe")
  end

  it "ignores self-comments from the business IG account" do
    comment_payload["entry"][0]["changes"][0]["value"]["from"]["id"] = ig_user_id
    messages = adapter.process(business, comment_payload)
    expect(messages).to be_empty
  end

  it "is idempotent for duplicate webhooks" do
    adapter.process(business, comment_payload)
    messages = adapter.process(business, comment_payload)
    expect(messages).to be_empty
    expect(Conversation.count).to eq(1)
  end

  it "ignores blank comment text" do
    comment_payload["entry"][0]["changes"][0]["value"]["text"] = ""
    messages = adapter.process(business, comment_payload)
    expect(messages).to be_empty
  end
end
