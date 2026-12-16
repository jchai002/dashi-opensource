# Verifies platform transport acknowledgements, rejection classification, and unchanged application state.
require "rails_helper"

RSpec.describe Outbound::FacebookCommentReplyAdapter do
  let(:business) { create(:business, :with_facebook) }
  let(:conversation) do
    create(:conversation, business: business, platform: "facebook",
           conversation_type: :comment, platform_conversation_id: "comment_123")
  end
  let(:message) do
    create(:message, :approved, conversation: conversation,
           parent_platform_id: "comment_123",
           ai_draft: "Thanks for your comment!")
  end

  it "posts a reply to the comment via Graph API" do
    graph = instance_double(Koala::Facebook::API)
    allow(Koala::Facebook::API).to receive(:new).and_return(graph)
    allow(graph).to receive(:put_comment)

    described_class.new.deliver_reply(message, text: message.owner_response.presence || message.ai_draft)

    expect(graph).to have_received(:put_comment).with("comment_123", "Thanks for your comment!")
    expect(message.reload.status).to eq("approved")
  end

  it "revokes connection on auth error" do
    graph = instance_double(Koala::Facebook::API)
    allow(Koala::Facebook::API).to receive(:new).and_return(graph)
    allow(graph).to receive(:put_comment).and_raise(Koala::Facebook::AuthenticationError.new(401, "expired"))

    expect {
      described_class.new.deliver_reply(message, text: message.owner_response.presence || message.ai_draft)
    }.to raise_error(Outbound::DeliveryRejected)

    fb_conn = business.platform_connections.find_by(platform: "facebook")
    expect(fb_conn.reload.status).to eq("revoked")
  end
end
