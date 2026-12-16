require "rails_helper"

RSpec.describe ExpireMessageJob, type: :job do
  it "expires a pending_approval message" do
    message = create(:message, :with_draft)
    ExpireMessageJob.perform_now(message.id)
    expect(message.reload.status).to eq("expired")
  end

  it "does not expire an already approved message" do
    message = create(:message, :approved)
    ExpireMessageJob.perform_now(message.id)
    expect(message.reload.status).to eq("approved")
  end

  it "does not expire an already sent message" do
    message = create(:message, :approved)
    message.update!(status: :sent)
    ExpireMessageJob.perform_now(message.id)
    expect(message.reload.status).to eq("sent")
  end
end
