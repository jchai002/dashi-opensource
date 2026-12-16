require "rails_helper"

# Integration test: Google review → Brain drafts public reply.
# Replays historical Gemini answers at the provider interface; no HTTP or current-model quality claim.
RSpec.describe "Review draft pipeline", type: :integration do
  let(:business) { create(:business) }

  describe "positive 5-star review" do
    let(:conversation) { create(:conversation, business: business, platform: "google") }
    let(:message) do
      create(:message, conversation: conversation,
             content: "★★★★★\n\nAmazing service! Jane did a wonderful job on my nails. Will definitely come back.")
    end

    it "drafts a warm, professional public reply" do
      replay_gemini_response("review_draft_positive") do
        Brain.new.handle_inbound(message)
      end

      message.reload
      expect(message.status).to eq("pending_approval")
      expect(message.ai_draft).to be_present
      # Should thank the reviewer
      expect(message.ai_draft.downcase).to match(/thank|appreciate/)
      expect(message.confidence_score).to be >= 0.7
    end
  end

  describe "negative 1-star review" do
    let(:conversation) { create(:conversation, business: business, platform: "google") }
    let(:message) do
      create(:message, conversation: conversation,
             content: "★☆☆☆☆\n\nTerrible experience. Had to wait 45 minutes past my appointment. Staff was rude.")
    end

    it "drafts an empathetic reply with contact info" do
      replay_gemini_response("review_draft_negative") do
        Brain.new.handle_inbound(message)
      end

      message.reload
      expect(message.status).to eq("pending_approval")
      expect(message.ai_draft).to be_present
      # Should acknowledge the issue, not be defensive
      expect(message.ai_draft.downcase).to match(/sorry|apologize|understand/)
      # Should not fabricate excuses
      expect(message.ai_draft).not_to include("our system was down")
    end
  end
end
