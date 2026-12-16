require "rails_helper"

# Integration test: Ambiguous owner replies → OwnerIntentClassifier.
# Replays historical Gemini answers at the provider interface; no HTTP or current-model quality claim.
# Each scenario gets its own cassette since the prompt varies.
RSpec.describe "Intent classification", type: :integration do
  let(:business) { create(:business) }
  let(:conversation) { create(:conversation, business: business) }
  let(:message) { create(:message, :with_draft, conversation: conversation) }
  let(:classifier) { OwnerIntentClassifier.new }

  describe "approve intent" do
    it "classifies 'looks good send it'" do
      replay_gemini_response("intent_approve_english") do
        expect(classifier.classify("looks good send it", message)).to eq(:approve)
      end
    end

    it "classifies '好的发吧' (Chinese: ok send it)" do
      replay_gemini_response("intent_approve_chinese") do
        expect(classifier.classify("好的发吧", message)).to eq(:approve)
      end
    end

    it "classifies '👍'" do
      replay_gemini_response("intent_approve_emoji") do
        expect(classifier.classify("👍", message)).to eq(:approve)
      end
    end
  end

  describe "reject intent" do
    it "classifies 'skip this one'" do
      replay_gemini_response("intent_reject_english") do
        expect(classifier.classify("skip this one", message)).to eq(:reject)
      end
    end

    it "classifies '不要发' (Chinese: don't send)" do
      replay_gemini_response("intent_reject_chinese") do
        expect(classifier.classify("不要发", message)).to eq(:reject)
      end
    end
  end

  describe "revise intent" do
    it "classifies 'make it shorter'" do
      replay_gemini_response("intent_revise_english") do
        expect(classifier.classify("make it shorter", message)).to eq(:revise)
      end
    end

    it "classifies '加上我们的电话' (Chinese: add our phone)" do
      replay_gemini_response("intent_revise_chinese") do
        expect(classifier.classify("加上我们的电话", message)).to eq(:revise)
      end
    end
  end
end
