# Ensures bulk review drafting enters the same durable delivery path without claiming delivery completed.
require "rails_helper"

RSpec.describe BulkReplyReviewsJob, type: :job do
  let(:business) { create(:business, :with_google) }
  let!(:message) { create(:message, status: :unprocessed, conversation: create(:conversation, platform: "google", business: business)) }

  it "prepares a shared delivery and suppresses the bulk auto-reply FYI" do
    brain = instance_double(Brain)
    allow(Brain).to receive(:new).and_return(brain)
    allow(brain).to receive(:handle_inbound) { |m| m.update!(ai_draft: "Thank you!", status: :pending_approval) }
    job = described_class.new
    allow(job).to receive(:has_headroom?).and_return(true)
    allow(job).to receive(:sleep)
    allow(job).to receive(:broadcast_toast)
    job.perform(business.id)
    expect(message.reload).to be_approved
    expect(message.outbound_delivery.body).to eq("Thank you!")
    expect(message.outbound_delivery.notify_owner?).to be(false)
    expect(job).to have_received(:broadcast_toast).with(business,
      I18n.t("flash.bulk_reviews_queued", replied: 1, skipped: 0), stream: [business, :google_reviews])
  end
end
