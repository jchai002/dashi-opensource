# Exercises durable delivery, duplicate jobs, known rejection, and ambiguous remote acceptance.
require "rails_helper"

RSpec.describe DeliverOutboundReplyJob, type: :job do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:message) { create(:message, :approved, conversation: create(:conversation, platform: "facebook")) }
  let(:booking) { create(:booking, business: message.business) }
  let(:confirmation) do
    OutboundDelivery.create!(message: message, body: "Your appointment is confirmed.",
      booking_ids: [booking.id], next_attempt_at: Time.current)
  end
  let(:adapter) { instance_double(Outbound::FacebookReplyAdapter) }

  before do
    allow(Outbound::FacebookReplyAdapter).to receive(:new).and_return(adapter)
    allow(adapter).to receive(:deliver_reply).and_return("remote-123")
  end

  it "sends the saved text after the booking commit and persists the remote ID" do
    confirmation
    message.update!(ai_draft: "unapproved later text", owner_response: "unapproved later text")
    described_class.perform_now(confirmation.id)
    expect(adapter).to have_received(:deliver_reply).with(message, text: confirmation.body)
    expect(confirmation.reload).to be_sent
    expect(confirmation.remote_reference).to eq("remote-123")
    expect(message.reload).to be_sent
    expect(booking.reload).to be_confirmed
  end

  it "does not deliver twice for duplicate jobs" do
    2.times { described_class.perform_now(confirmation.id) }
    expect(adapter).to have_received(:deliver_reply).once
  end

  it "keeps the booking on explicit permanent rejection" do
    allow(adapter).to receive(:deliver_reply).and_raise(Outbound::DeliveryRejected.new("rejected"))
    described_class.perform_now(confirmation.id)
    expect(confirmation.reload).to be_failed
    expect(message.reload).to be_send_failed
    expect(booking.reload).to be_confirmed
    expect(NotifySendFailureJob).to have_been_enqueued.with(message.id)
  end

  it "retries only explicit retryable rejections, at most three times" do
    allow(adapter).to receive(:deliver_reply).and_raise(Outbound::DeliveryRejected.new("rate limited", retryable: true))
    confirmation
    3.times do
      travel_to 2.minutes.from_now do
        described_class.perform_now(confirmation.id)
      end
      confirmation.reload.update!(next_attempt_at: Time.current) if confirmation.reload.pending?
    end
    expect(confirmation.reload.attempts).to eq(3)
    expect(confirmation).to be_failed
    expect(booking.reload).to be_confirmed
  end

  it "does not retry an ambiguous timeout or roll back the booking" do
    allow(adapter).to receive(:deliver_reply).and_raise(Net::ReadTimeout)
    2.times { described_class.perform_now(confirmation.id) }
    expect(confirmation.reload).to be_unknown
    expect(adapter).to have_received(:deliver_reply).once
    expect(booking.reload).to be_confirmed
    expect(message.reload).to be_send_failed
  end

  it "treats accepted remotely but failed local persistence as unknown" do
    allow_any_instance_of(Message).to receive(:update!).and_call_original
    allow_any_instance_of(Message).to receive(:update!).with(status: :sent).and_raise(ActiveRecord::ConnectionTimeoutError)
    described_class.perform_now(confirmation.id)
    expect(confirmation.reload).to be_unknown
    expect(confirmation.remote_reference).to be_nil
    expect(booking.reload).to be_confirmed
    described_class.perform_now(confirmation.id)
    expect(adapter).to have_received(:deliver_reply).once
  end

  it "recovers a missed enqueue and marks an abandoned send unknown without resending" do
    confirmation.update!(status: :sending, claimed_at: 11.minutes.ago)
    RecoverOutboundDeliveriesJob.perform_now
    expect(confirmation.reload).to be_unknown
    expect(message.reload).to be_send_failed
    expect(adapter).not_to have_received(:deliver_reply)
    confirmation.reconcile!(delivered: false)
    clear_enqueued_jobs
    RecoverOutboundDeliveriesJob.perform_now
    expect(described_class).to have_been_enqueued.with(confirmation.id)
  end

  it "allows an operator to reconcile remote acceptance without another send" do
    confirmation.update!(status: :unknown)
    confirmation.reconcile!(delivered: true, remote_reference: "verified-123")
    described_class.perform_now(confirmation.id)
    expect(confirmation.reload).to be_sent
    expect(message.reload).to be_sent
    expect(adapter).not_to have_received(:deliver_reply)
  end

  it "does not let the ordinary retry path reset an unknown delivery" do
    confirmation.update!(status: :unknown)
    message.update!(status: :approved)
    PostResponseJob.perform_now(message.id)
    expect(confirmation.reload).to be_unknown
    expect(message.reload).to be_send_failed
    expect(adapter).not_to have_received(:deliver_reply)
  end
end
