require "rails_helper"

RSpec.describe Billing::UsageLimiter do
  describe ".consume!" do
    let(:business) { create(:business, monthly_ai_content_actions_limit: 1) }

    it "records usage when the category has remaining quota" do
      event = described_class.consume!(
        business,
        category: :content_action,
        source: "spec.content",
        metadata: { platform: "instagram" }
      )

      expect(event).to be_persisted
      expect(event.category).to eq("content_action")
      expect(business.billing_usage_count(:content_action)).to eq(1)
    end

    it "raises when the category is out of quota" do
      create(:billing_usage_event, business: business, category: "content_action")

      expect {
        described_class.consume!(business, category: :content_action, source: "spec.content")
      }.to raise_error(Billing::LimitExceeded)
    end
  end
end
