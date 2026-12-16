# Verifies platform transport acknowledgements, rejection classification, and unchanged application state.
require "rails_helper"

RSpec.describe Outbound::InstagramCommentReplyAdapter do
  let(:business) { create(:business, :with_instagram) }
  let(:conversation) do
    create(:conversation, business: business, platform: "instagram",
           conversation_type: :comment, platform_conversation_id: "ig_comment_123")
  end
  let(:message) do
    create(:message, :approved, conversation: conversation,
           parent_platform_id: "ig_comment_123",
           ai_draft: "Thank you!")
  end

  it "posts a reply to the comment via Instagram Graph API" do
    stub_request(:post, %r{graph\.instagram\.com/v22\.0/ig_comment_123/replies})
      .to_return(status: 200, body: { id: "reply_456" }.to_json)

    described_class.new.deliver_reply(message, text: message.owner_response.presence || message.ai_draft)

    expect(message.reload.status).to eq("approved")
  end

  it "revokes connection on auth error" do
    stub_request(:post, %r{graph\.instagram\.com/v22\.0/ig_comment_123/replies})
      .to_return(status: 401, body: { error: { code: 190, message: "expired" } }.to_json)

    expect {
      described_class.new.deliver_reply(message, text: message.owner_response.presence || message.ai_draft)
    }.to raise_error(Outbound::DeliveryRejected)

    ig_conn = business.platform_connections.find_by(platform: "instagram")
    expect(ig_conn.reload.status).to eq("revoked")
  end
end
