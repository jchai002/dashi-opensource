# Post-send owner notifications and edit analysis must use the delivered snapshot, not a later draft edit.
require "rails_helper"

RSpec.describe "Delivered reply context" do
  let(:message) { create(:message, :approved) }
  let(:delivery) do
    OutboundDelivery.create!(message: message, body: "Actual customer reply", status: :sent,
      next_attempt_at: Time.current)
  end

  it "shows the delivered reply in the owner's FYI" do
    delivery
    message.business.update!(notification_channel: "sms")
    allow_any_instance_of(Business).to receive(:notifications_deliverable?).and_return(true)
    adapter = instance_double(Outbound::SmsAdapter, send_raw: nil)
    allow(Outbound::SmsAdapter).to receive(:new).and_return(adapter)
    message.update!(ai_draft: "Later unapproved text")
    NotifyAutoReplyJob.perform_now(message.id, delivery_id: delivery.id)
    expect(adapter).to have_received(:send_raw) do |business, body|
      expect(business).to eq(message.business)
      expect(body).to include("Actual customer reply")
      expect(body).not_to include("Later unapproved text")
    end
  end

  it "analyzes the delivered text instead of a changed draft" do
    delivery
    message.update!(original_ai_draft: "Original AI answer", ai_draft: "Later unapproved text")
    job = AnalyzeEditJob.new
    allow(job).to receive(:classify_edit).and_return(nil)
    job.perform(message.id, delivery_id: delivery.id)
    expect(job).to have_received(:classify_edit).with("Original AI answer", "Actual customer reply", nil, message.business)
  end
end
