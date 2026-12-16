require "rails_helper"

RSpec.describe ProcessWebhookJob, type: :job do
  let(:business) { create(:business, :with_facebook) }

  let(:payload) do
    {
      "entry" => [{
        "messaging" => [{
          "sender" => { "id" => "user_123" },
          "message" => { "mid" => "mid_abc", "text" => "Hello" }
        }]
      }]
    }
  end

  before do
    allow_any_instance_of(Koala::Facebook::API).to receive(:get_object)
      .and_return({ "first_name" => "John", "last_name" => "Doe" })
  end

  describe "#perform" do
    it "processes facebook payload and enqueues DraftResponseJob with delay" do
      expect {
        ProcessWebhookJob.perform_now(business.id, "facebook", payload)
      }.to have_enqueued_job(DraftResponseJob).at(a_value > Time.current)

      expect(Message.last.status).to eq("unprocessed")
    end

    it "processes instagram payload" do
      adapter = instance_double(Inbound::InstagramAdapter)
      allow(Inbound::InstagramAdapter).to receive(:new).and_return(adapter)

      message = create(:message, status: :unprocessed)
      allow(adapter).to receive(:process).and_return([message])

      expect {
        ProcessWebhookJob.perform_now(business.id, "instagram", payload)
      }.to have_enqueued_job(DraftResponseJob).at(a_value > Time.current)
    end

    it "raises for unknown platform" do
      expect {
        ProcessWebhookJob.perform_now(business.id, "twitter", payload)
      }.to raise_error(ArgumentError, /Unknown platform/)
    end

    it "does not enqueue DraftResponseJob for non-unprocessed messages" do
      adapter = instance_double(Inbound::FacebookAdapter)
      allow(Inbound::FacebookAdapter).to receive(:new).and_return(adapter)

      message = create(:message, status: :pending_approval, ai_draft: "Draft")
      allow(adapter).to receive(:process).and_return([message])

      expect {
        ProcessWebhookJob.perform_now(business.id, "facebook", payload)
      }.not_to have_enqueued_job(DraftResponseJob)
    end
  end
end
