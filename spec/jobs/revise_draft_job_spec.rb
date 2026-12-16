require "rails_helper"

RSpec.describe ReviseDraftJob, type: :job do
  let(:message) { create(:message, :revising) }

  it "calls Brain#revise_draft and enqueues SendNotificationJob" do
    mock_brain = instance_double(Brain)
    allow(Brain).to receive(:new).and_return(mock_brain)
    allow(mock_brain).to receive(:revise_draft) do
      message.update!(status: :pending_approval, ai_draft: "Revised draft")
    end

    expect {
      ReviseDraftJob.perform_now(message.id)
    }.to have_enqueued_job(SendNotificationJob).with(message.id)
  end

  it "does nothing if message is not revising" do
    message = create(:message, :with_draft) # pending_approval

    expect(Brain).not_to receive(:new)
    ReviseDraftJob.perform_now(message.id)
  end
end
