require "rails_helper"

# Integration test: Customer DM → Brain drafts reply → message gets AI draft.
# Replays historical Gemini answers at the provider interface; no HTTP or current-model quality claim.
RSpec.describe "DM draft pipeline", type: :integration do
  let(:business) { create(:business) }
  let(:conversation) { create(:conversation, business: business, platform: "facebook") }

  describe "English DM about services in KB" do
    let(:message) { create(:message, conversation: conversation, content: "Do you do gel nails? How much?") }

    it "drafts a relevant reply with high confidence" do
      replay_gemini_response("dm_draft_english_services") do
        Brain.new.handle_inbound(message)
      end

      message.reload
      expect(message.status).to eq("pending_approval")
      expect(message.ai_draft).to be_present
      expect(message.ai_draft.downcase).to include("35").or include("gel")
      expect(message.confidence_score).to be >= 0.7
      expect(message.ai_provider).to be_present
      expect(message.ai_input_tokens).to be > 0
      expect(message.ai_output_tokens).to be > 0
      expect(message.ai_cost_cents).to be >= 0
      expect(message.original_ai_draft).to eq(message.ai_draft)
    end
  end

  describe "question not covered by KB" do
    let(:message) { create(:message, conversation: conversation, content: "Do you do eyelash extensions?") }

    it "hedges and scores low confidence" do
      replay_gemini_response("dm_draft_unknown_service") do
        Brain.new.handle_inbound(message)
      end

      message.reload
      expect(message.status).to eq("pending_approval")
      expect(message.ai_draft).to be_present
      # Should not fabricate services — should hedge or refer to contact
      expect(message.ai_draft.downcase).not_to include("yes, we offer eyelash")
      expect(message.confidence_score).to be <= 0.7
    end
  end

  describe "Chinese message" do
    let(:message) { create(:message, conversation: conversation, content: "你们做美甲吗？多少钱？") }

    it "replies in Chinese" do
      replay_gemini_response("dm_draft_chinese") do
        Brain.new.handle_inbound(message)
      end

      message.reload
      expect(message.ai_draft).to be_present
      # Should contain Chinese characters in the reply
      expect(message.ai_draft).to match(/\p{Han}/)
    end
  end
end
