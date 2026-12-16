require "rails_helper"

RSpec.describe "Webhooks::Twilio", type: :request do
  let(:business) { create(:business, notification_address: "+14155551234", sms_number: "+14155551234") }
  let(:conversation) { create(:conversation, business: business) }
  let!(:message) { create(:message, :with_draft, conversation: conversation, notified_at: 1.minute.ago) }

  before do
    ENV["TWILIO_AUTH_TOKEN"] = "test_auth_token"
    # Stub Twilio signature validation to pass
    allow_any_instance_of(Twilio::Security::RequestValidator).to receive(:validate).and_return(true)
    # Default: classifier returns :revise for non-explicit replies
    allow_any_instance_of(OwnerIntentClassifier).to receive(:classify).and_return(:revise)
  end

  after do
    ENV.delete("TWILIO_AUTH_TOKEN")
  end

  describe "POST /webhooks/twilio" do
    it "approves message when owner replies '1'" do
      post "/webhooks/twilio", params: { "From" => "+14155551234", "Body" => "1" }

      expect(response).to have_http_status(:ok)
      expect(message.reload.status).to eq("approved")
    end

    it "marks message as revising when owner replies with custom text" do
      post "/webhooks/twilio", params: { "From" => "+14155551234", "Body" => "Custom response here" }

      expect(response).to have_http_status(:ok)
      message.reload
      expect(message.status).to eq("revising")
      expect(message.owner_response).to eq("Custom response here")
    end

    it "enqueues ReviseDraftJob when owner replies with custom text" do
      expect {
        post "/webhooks/twilio", params: { "From" => "+14155551234", "Body" => "Custom response here" }
      }.to have_enqueued_job(ReviseDraftJob).with(message.id)
    end

    it "enqueues PostResponseJob after approval" do
      expect {
        post "/webhooks/twilio", params: { "From" => "+14155551234", "Body" => "1" }
      }.to have_enqueued_job(PostResponseJob).with(message.id)
    end

    it "rejects message when owner replies '2'" do
      post "/webhooks/twilio", params: { "From" => "+14155551234", "Body" => "2" }

      expect(response).to have_http_status(:ok)
      expect(message.reload.status).to eq("rejected")
    end

    it "handles WhatsApp prefix in From number" do
      post "/webhooks/twilio", params: { "From" => "whatsapp:+14155551234", "Body" => "1" }

      expect(response).to have_http_status(:ok)
      expect(message.reload.status).to eq("approved")
    end

    it "returns ok for unknown phone numbers" do
      post "/webhooks/twilio", params: { "From" => "+19999999999", "Body" => "1" }
      expect(response).to have_http_status(:ok)
    end

    it "returns ok when no pending messages" do
      message.update!(status: :sent)
      post "/webhooks/twilio", params: { "From" => "+14155551234", "Body" => "1" }
      expect(response).to have_http_status(:ok)
    end

    context "intent classification for ambiguous replies" do
      it "approves when classifier detects approve intent" do
        allow_any_instance_of(OwnerIntentClassifier).to receive(:classify).and_return(:approve)

        post "/webhooks/twilio", params: { "From" => "+14155551234", "Body" => "looks good" }

        expect(response).to have_http_status(:ok)
        expect(message.reload.status).to eq("approved")
      end

      it "rejects when classifier detects reject intent" do
        allow_any_instance_of(OwnerIntentClassifier).to receive(:classify).and_return(:reject)

        post "/webhooks/twilio", params: { "From" => "+14155551234", "Body" => "skip this" }

        expect(response).to have_http_status(:ok)
        expect(message.reload.status).to eq("rejected")
      end

      it "revises when classifier detects revise intent" do
        allow_any_instance_of(OwnerIntentClassifier).to receive(:classify).and_return(:revise)

        post "/webhooks/twilio", params: { "From" => "+14155551234", "Body" => "make it shorter" }

        expect(response).to have_http_status(:ok)
        expect(message.reload.status).to eq("revising")
      end

      it "does not call classifier for explicit '1'" do
        expect_any_instance_of(OwnerIntentClassifier).not_to receive(:classify)

        post "/webhooks/twilio", params: { "From" => "+14155551234", "Body" => "1" }
        expect(message.reload.status).to eq("approved")
      end

      it "does not call classifier for explicit '2'" do
        expect_any_instance_of(OwnerIntentClassifier).not_to receive(:classify)

        post "/webhooks/twilio", params: { "From" => "+14155551234", "Body" => "2" }
        expect(message.reload.status).to eq("rejected")
      end
    end

    context "sequential notification queue" do
      let(:other_conversation) { create(:conversation, business: business) }
      let!(:queued_message) { create(:message, :with_draft, conversation: other_conversation, notified_at: nil) }

      it "enqueues SendNotificationJob for next pending message after approval" do
        expect {
          post "/webhooks/twilio", params: { "From" => "+14155551234", "Body" => "1" }
        }.to have_enqueued_job(SendNotificationJob).with(queued_message.id)
      end

      it "enqueues SendNotificationJob for next pending message after rejection" do
        expect {
          post "/webhooks/twilio", params: { "From" => "+14155551234", "Body" => "2" }
        }.to have_enqueued_job(SendNotificationJob).with(queued_message.id)
      end

      it "does not enqueue next notification on revision (message stays in pipeline)" do
        expect {
          post "/webhooks/twilio", params: { "From" => "+14155551234", "Body" => "Make it friendlier" }
        }.not_to have_enqueued_job(SendNotificationJob)
      end
    end
  end
end
