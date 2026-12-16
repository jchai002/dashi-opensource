# Verifies owner approval classification and its fast provider selection.
require "rails_helper"

RSpec.describe OwnerIntentClassifier do
  let(:business) { create(:business) }
  let(:conversation) { create(:conversation, business: business) }
  let(:message) { create(:message, :with_draft, conversation: conversation) }

  let(:mock_provider) { instance_double(AI::Provider) }
  let(:classifier) { OwnerIntentClassifier.new(provider: mock_provider) }

  describe "#classify" do
    it "returns :approve when AI responds APPROVE" do
      stub_ai_response("APPROVE")
      expect(classifier.classify("looks good", message)).to eq(:approve)
    end

    it "returns :reject when AI responds REJECT" do
      stub_ai_response("REJECT")
      expect(classifier.classify("skip this one", message)).to eq(:reject)
    end

    it "returns :revise when AI responds REVISE" do
      stub_ai_response("REVISE")
      expect(classifier.classify("make it shorter", message)).to eq(:revise)
    end

    it "returns :revise for blank text without calling AI" do
      expect(mock_provider).not_to receive(:draft)
      expect(classifier.classify("", message)).to eq(:revise)
    end

    it "returns :revise for nil text without calling AI" do
      expect(mock_provider).not_to receive(:draft)
      expect(classifier.classify(nil, message)).to eq(:revise)
    end

    it "defaults to :revise when AI returns unexpected text" do
      stub_ai_response("SOMETHING_RANDOM")
      expect(classifier.classify("hmm", message)).to eq(:revise)
    end

    it "defaults to :revise on AI error" do
      allow(mock_provider).to receive(:draft).and_raise(RuntimeError, "API down")
      expect(classifier.classify("send it", message)).to eq(:revise)
    end

    it "logs AI usage" do
      stub_ai_response("APPROVE")
      expect { classifier.classify("ok", message) }
        .to change(AIUsageLog, :count).by(1)

      log = AIUsageLog.last
      expect(log.caller).to eq("owner_intent_classifier")
      expect(log.business).to eq(business)
    end

    it "handles APPROVE with surrounding whitespace" do
      stub_ai_response("  APPROVE  \n")
      expect(classifier.classify("yes", message)).to eq(:approve)
    end

    it "handles lowercase response" do
      stub_ai_response("approve")
      expect(classifier.classify("yes", message)).to eq(:approve)
    end

    it "includes draft snippet in prompt" do
      allow(mock_provider).to receive(:draft) do |args|
        expect(args[:prompt]).to include(message.ai_draft.truncate(200))
        ai_response("APPROVE")
      end

      classifier.classify("ok", message)
    end

    it "uses max_tokens of 20 for efficiency" do
      allow(mock_provider).to receive(:draft) do |args|
        expect(args[:max_tokens]).to eq(20)
        ai_response("APPROVE")
      end

      classifier.classify("ok", message)
    end
  end

  describe ".default_provider" do
    it "uses gemini-3.5-flash-lite when Gemini key is set" do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return("test-key")
      allow(ENV).to receive(:fetch).with("GEMINI_API_KEY").and_return("test-key")

      provider = OwnerIntentClassifier.default_provider
      expect(provider).to be_a(AI::Providers::GeminiProvider)
      expect(provider.model).to eq("gemini-3.5-flash-lite")
    end

    it "falls back to mock provider when no API keys set" do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return(nil)
      allow(ENV).to receive(:[]).with("ANTHROPIC_API_KEY").and_return(nil)

      provider = OwnerIntentClassifier.default_provider
      expect(provider).to be_a(AI::Providers::MockProvider)
    end
  end

  private

  def stub_ai_response(text)
    allow(mock_provider).to receive(:draft).and_return(ai_response(text))
  end

  def ai_response(text)
    AI::Response.new(
      text: text,
      model: "gemini-2.5-flash-lite",
      latency_ms: 30,
      input_tokens: 100,
      output_tokens: 5,
      cost_cents: 0.001
    )
  end
end
