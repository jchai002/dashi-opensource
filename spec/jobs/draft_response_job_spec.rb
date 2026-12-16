require "rails_helper"

RSpec.describe DraftResponseJob, type: :job do
  let(:message) { create(:message) }

  it "calls Brain and enqueues SendNotificationJob" do
    mock_brain = instance_double(Brain)
    allow(Brain).to receive(:new).and_return(mock_brain)
    allow(mock_brain).to receive(:handle_inbound) do
      message.update!(status: :pending_approval, ai_draft: "Draft response")
    end

    expect { DraftResponseJob.perform_now(message.id) }
      .to have_enqueued_job(SendNotificationJob).with(message.id)
  end

  it "does nothing if message is not pending_draft" do
    message.update!(status: :pending_approval, ai_draft: "Already drafted")

    expect(Brain).not_to receive(:new)
    DraftResponseJob.perform_now(message.id)
  end
end
