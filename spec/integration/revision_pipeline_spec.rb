require "rails_helper"

# Integration test: Owner feedback → Brain revises draft.
# Replays historical Gemini answers at the provider interface; no HTTP or current-model quality claim.
RSpec.describe "Revision pipeline", type: :integration do
  let(:business) { create(:business) }
  let(:conversation) { create(:conversation, business: business, platform: "facebook") }

  describe "owner asks to shorten the draft" do
    let(:message) do
      create(:message, :with_draft, conversation: conversation,
             content: "What are your hours?",
             ai_draft: "Thank you so much for reaching out to Test Nail Salon! We are open Monday through Saturday from 10am to 7pm. We would love to see you! Please let us know if you have any other questions.",
             original_ai_draft: "Thank you so much for reaching out to Test Nail Salon! We are open Monday through Saturday from 10am to 7pm. We would love to see you! Please let us know if you have any other questions.",
             status: :revising,
             owner_response: "Make it shorter, just the hours")
    end

    it "produces a shorter revised draft" do
      replay_gemini_response("revision_make_shorter") do
        Brain.new.revise_draft(message)
      end

      message.reload
      expect(message.status).to eq("pending_approval")
      expect(message.ai_draft).to be_present
      expect(message.ai_draft.length).to be < 150
      # Original should be preserved
      expect(message.original_ai_draft).to include("Thank you so much")
      expect(message.ai_draft).not_to eq(message.original_ai_draft)
    end
  end

  describe "owner asks to add specific info" do
    let(:message) do
      create(:message, :with_draft, conversation: conversation,
             content: "Do you do gel nails?",
             ai_draft: "Yes, we offer gel manicures!",
             original_ai_draft: "Yes, we offer gel manicures!",
             status: :revising,
             owner_response: "Add the price")
    end

    it "incorporates the requested information" do
      replay_gemini_response("revision_add_price") do
        Brain.new.revise_draft(message)
      end

      message.reload
      expect(message.status).to eq("pending_approval")
      expect(message.ai_draft).to be_present
      # Should include the price from KB ($35)
      expect(message.ai_draft).to include("35")
    end
  end
end
