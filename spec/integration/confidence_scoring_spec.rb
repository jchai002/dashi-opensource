require "rails_helper"

# Integration test: Verify confidence scoring with saved historical AI answers.
# Tests that confidence tags are correctly parsed and that the hallucinated
# price detector catches fabricated dollar amounts.
RSpec.describe "Confidence scoring", type: :integration do
  let(:business) { create(:business) }
  let(:conversation) { create(:conversation, business: business, platform: "facebook") }

  describe "known information produces high confidence" do
    let(:message) { create(:message, conversation: conversation, content: "How much is a gel manicure?") }

    it "scores high confidence for KB-backed answers" do
      replay_gemini_response("confidence_high_known_info") do
        Brain.new.handle_inbound(message)
      end

      message.reload
      expect(message.confidence_score).to be >= 0.7
      # Draft should mention $35 (from KB)
      expect(message.ai_draft).to include("35")
    end
  end

  describe "unknown information produces low confidence" do
    let(:message) { create(:message, conversation: conversation, content: "Do you do hair coloring? How much?") }

    it "scores low confidence when KB doesn't cover the topic" do
      replay_gemini_response("confidence_low_unknown_info") do
        Brain.new.handle_inbound(message)
      end

      message.reload
      expect(message.confidence_score).to be <= 0.7
    end
  end

  describe "hallucinated price detection" do
    let(:message) { create(:message, conversation: conversation, content: "How much is a full set of acrylics?") }

    it "downgrades confidence if draft contains prices not in KB" do
      replay_gemini_response("confidence_hallucinated_price") do
        Brain.new.handle_inbound(message)
      end

      message.reload
      # KB only has $35 and $30 — if AI invented a price for acrylics,
      # confidence should be downgraded to LOW (0.3)
      if message.ai_draft.match?(/\$\d/) && !message.ai_draft.match?(/\$35|\$30/)
        expect(message.confidence_score).to eq(0.3)
      end
    end
  end

  describe "confidence tag stripping" do
    let(:message) { create(:message, conversation: conversation, content: "What are your hours?") }

    it "strips the confidence tag from the visible draft" do
      replay_gemini_response("confidence_tag_stripping") do
        Brain.new.handle_inbound(message)
      end

      message.reload
      expect(message.ai_draft).not_to match(/\[CONFIDENCE:/)
      # But confidence_score should be set from the tag
      expect(message.confidence_score).to be_present
    end
  end
end
