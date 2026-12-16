# Runs approved replies through the shared outbox and actual adapters with mocked platform HTTP.
require "rails_helper"

RSpec.describe "Customer reply delivery" do
  include ActiveJob::TestHelper

  def deliver(message)
    PostResponseJob.perform_now(message.id)
    delivery = message.reload.outbound_delivery
    expect(delivery).to be_pending
    expect(delivery.booking_ids).to eq([])
    DeliverOutboundReplyJob.perform_now(delivery.id)
    expect(delivery.reload).to be_sent
    expect(message.reload).to be_sent
    delivery
  end

  it "delivers a regular Facebook DM and does not repeat it on duplicate approval jobs" do
    message = create(:message, :approved, conversation: create(:conversation,
      business: create(:business, :with_facebook)))
    graph = instance_double(Koala::Facebook::API)
    allow(Koala::Facebook::API).to receive(:new).and_return(graph)
    allow(graph).to receive(:put_connections).and_return({ "message_id" => "dm-123" })
    delivery = deliver(message)
    PostResponseJob.perform_now(message.id)
    DeliverOutboundReplyJob.perform_now(delivery.id)
    expect(graph).to have_received(:put_connections).once
    expect(delivery.remote_reference).to eq("dm-123")
  end

  it "delivers a regular Instagram DM" do
    message = create(:message, :approved, conversation: create(:conversation, platform: "instagram",
      business: create(:business, :with_instagram)))
    stub_request(:post, "https://graph.instagram.com/v22.0/me/messages")
      .to_return(status: 200, body: { message_id: "ig-dm-123" }.to_json)
    expect(deliver(message).remote_reference).to eq("ig-dm-123")
  end

  it "delivers a Facebook comment reply" do
    message = create(:message, :approved, conversation: create(:conversation, conversation_type: :comment,
      business: create(:business, :with_facebook)))
    graph = instance_double(Koala::Facebook::API)
    allow(Koala::Facebook::API).to receive(:new).and_return(graph)
    allow(graph).to receive(:put_comment).and_return({ "id" => "comment-reply-123" })
    expect(deliver(message).remote_reference).to eq("comment-reply-123")
  end

  it "delivers an Instagram comment reply" do
    message = create(:message, :approved, conversation: create(:conversation, platform: "instagram",
      conversation_type: :comment, platform_conversation_id: "parent-123",
      business: create(:business, :with_instagram)))
    stub_request(:post, "https://graph.instagram.com/v22.0/parent-123/replies")
      .to_return(status: 200, body: { id: "ig-reply-123" }.to_json)
    expect(deliver(message).remote_reference).to eq("ig-reply-123")
  end

  it "delivers a Google review reply and a later edit as separate versions" do
    business = create(:business, :with_google)
    connection = business.google_connection
    message = create(:message, :approved, conversation: create(:conversation, platform: "google",
      platform_conversation_id: "review-123", business: business))
    resource = "#{connection.credentials['account_id']}/#{connection.platform_asset_id}/reviews/review-123/reply"
    request = stub_request(:put, "https://mybusiness.googleapis.com/v4/#{resource}")
      .to_return(status: 200, body: { comment: "accepted" }.to_json)
    first = deliver(message)
    message.start_reply_revision!(status: :approved, ai_draft: "Edited reply", owner_response: "Edited reply")
    second = deliver(message)
    expect(first.id).not_to eq(second.id)
    expect(first.body).not_to eq(second.body)
    expect(second.version).to eq(2)
    expect(second.remote_reference).to eq(resource)
    DeliverOutboundReplyJob.perform_now(first.id)
    expect(request).to have_been_requested.twice
    expect(message.reload).to be_sent
  end

  it "pauses a regular reply after a timeout and blocks a new revision" do
    message = create(:message, :approved)
    adapter = instance_double(Outbound::FacebookReplyAdapter)
    allow(Outbound::FacebookReplyAdapter).to receive(:new).and_return(adapter)
    allow(adapter).to receive(:deliver_reply).and_raise(Net::ReadTimeout)
    PostResponseJob.perform_now(message.id)
    delivery = message.reload.outbound_delivery
    2.times { DeliverOutboundReplyJob.perform_now(delivery.id) }
    expect(delivery.reload).to be_unknown
    expect(adapter).to have_received(:deliver_reply).once
    expect { message.start_reply_revision!(status: :approved) }.to raise_error(OutboundDelivery::Unresolved)
    expect(message.reload.reply_version).to eq(1)
  end

  it "recovers a regular pending reply missed by enqueueing" do
    message = create(:message, :approved)
    delivery = ApprovedReply.new.prepare!(message)
    clear_enqueued_jobs
    RecoverOutboundDeliveriesJob.perform_now
    expect(DeliverOutboundReplyJob).to have_been_enqueued.with(delivery.id)
  end

  it "never turns an unapproved draft into an eligible customer delivery" do
    message = create(:message, :with_draft)
    expect { PostResponseJob.perform_now(message.id) }.not_to change(OutboundDelivery, :count)
  end
end
