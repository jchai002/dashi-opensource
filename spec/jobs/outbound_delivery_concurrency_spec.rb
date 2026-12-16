# Uses committed PostgreSQL rows and concurrent workers to prove the send boundary and claim ownership.
require "rails_helper"
require "timeout"

RSpec.describe "Booking confirmation concurrency" do
  include ActiveJob::TestHelper
  self.use_transactional_tests = false

  it "exposes the committed appointment before HTTP and permits only one sender" do
    user = create(:user)
    business = create(:business, user: user)
    resource = create(:bookable_resource, business: business)
    conversation = create(:conversation, business: business, platform: "facebook")
    message = create(:message, :approved, conversation: conversation, booking_params: {
      "action" => "book", "customer" => "Synthetic customer", "resource" => resource.name,
      "date" => Date.tomorrow.to_s, "start" => "14:00", "end" => "15:00"
    })
    started = Queue.new
    release = Queue.new
    adapter = instance_double(Outbound::FacebookReplyAdapter)
    allow(Outbound::FacebookReplyAdapter).to receive(:new).and_return(adapter)
    allow(adapter).to receive(:deliver_reply) do
      raise "HTTP inside a transaction" if ActiveRecord::Base.connection.transaction_open?
      started << true
      release.pop
      "remote-123"
    end
    PostResponseJob.perform_now(message.id)
    confirmation = message.reload.outbound_delivery
    worker = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        DeliverOutboundReplyJob.perform_now(confirmation.id)
      end
    end
    Timeout.timeout(3) { started.pop }
    expect(business.bookings.confirmed.count).to eq(1)
    expect(confirmation.reload).to be_sending
    DeliverOutboundReplyJob.perform_now(confirmation.id)
    expect(adapter).to have_received(:deliver_reply).once
    release << true
    worker.join(3)
    worker.value
    expect(confirmation.reload).to be_sent
  ensure
    release << true if release
    worker&.join(3)
    business&.bookings&.destroy_all
    business&.destroy!
    user&.destroy!
    clear_enqueued_jobs
  end
end
