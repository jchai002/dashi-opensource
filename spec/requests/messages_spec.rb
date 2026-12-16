require "rails_helper"

RSpec.describe "Messages", type: :request do
  let!(:user_a) { create(:user) }
  let!(:business_a) { create(:business, user: user_a) }
  let!(:conversation_a) { create(:conversation, business: business_a) }
  let!(:message_a) { create(:message, :with_draft, conversation: conversation_a) }

  let!(:user_b) { create(:user) }
  let!(:business_b) { create(:business, user: user_b) }
  let!(:conversation_b) { create(:conversation, business: business_b) }
  let!(:message_b) { create(:message, :with_draft, conversation: conversation_b) }

  before { sign_in(user_a) }

  # --- Authorization: reject access to another business's messages ---

  describe "authorization" do
    it "rejects approve on another business's message" do
      post approve_message_path(message_b)

      expect(response).to be_redirect
      expect(flash[:alert]).to be_present
      expect(message_b.reload.status).to eq("pending_approval")
    end

    it "rejects reject on another business's message" do
      post reject_message_path(message_b)

      expect(response).to be_redirect
      expect(flash[:alert]).to be_present
      expect(message_b.reload.status).to eq("pending_approval")
    end

    it "rejects draft on another business's message" do
      post draft_message_path(message_b)

      expect(response).to be_redirect
      expect(flash[:alert]).to be_present
    end

    it "rejects update_reply on another business's message" do
      post update_reply_message_path(message_b), params: { reply_text: "hacked" }

      expect(response).to be_redirect
      expect(flash[:alert]).to be_present
      expect(message_b.reload.ai_draft).not_to eq("hacked")
    end

    it "rejects delete_reply on another business's message" do
      post delete_reply_message_path(message_b)

      expect(response).to be_redirect
      expect(flash[:alert]).to be_present
    end

    it "rejects update_draft on another business's message" do
      post update_draft_message_path(message_b), params: { reply_text: "hacked" }

      expect(response).to be_redirect
      expect(flash[:alert]).to be_present
      expect(message_b.reload.ai_draft).not_to eq("hacked")
    end

    it "rejects redraft on another business's message" do
      post redraft_message_path(message_b)

      expect(response).to be_redirect
      expect(flash[:alert]).to be_present
      expect(message_b.reload.status).to eq("pending_approval")
    end
  end

  # --- Positive tests: user acts on own messages ---

  describe "POST /messages/:id/approve" do
    it "approves own message" do
      post approve_message_path(message_a)

      expect(response).to be_redirect
      expect(message_a.reload.status).to eq("approved")
    end
  end

  describe "POST /messages/:id/reject" do
    it "rejects own message" do
      post reject_message_path(message_a)

      expect(response).to be_redirect
      expect(message_a.reload.status).to eq("rejected")
    end
  end

  describe "POST /messages/:id/retry_send" do
    it "requires reconciliation before retrying an unknown booking confirmation" do
      message_a.update!(status: :send_failed)
      confirmation = OutboundDelivery.create!(message: message_a, body: "Saved confirmation",
        next_attempt_at: Time.current, status: :unknown)
      expect { post retry_send_message_path(message_a) }.not_to have_enqueued_job(PostResponseJob)
      expect(flash[:alert]).to eq(I18n.t("flash.delivery_unknown"))
      expect(message_a.reload).to be_send_failed
      expect(confirmation.reload).to be_unknown
    end
  end

  describe "POST /messages/:id/update_draft" do
    it "updates draft on own message" do
      post update_draft_message_path(message_a), params: { reply_text: "edited draft" }

      expect(response).to be_redirect
      expect(message_a.reload.ai_draft).to eq("edited draft")
    end
  end

  describe "POST /messages/:id/redraft" do
    it "redrafts own message" do
      post redraft_message_path(message_a)

      expect(response).to be_redirect
      expect(message_a.reload.status).to eq("pending_draft")
    end
  end
end
