# Verifies Stripe subscription events sync onto Dashi business billing state.
require "rails_helper"

RSpec.describe Billing::StripeWebhookHandler do
  describe ".call" do
    let(:business) { create(:business) }
    let(:period_start) { Time.zone.parse("2026-07-24 08:00:00").to_i }
    let(:period_end) { Time.zone.parse("2026-08-24 08:00:00").to_i }

    it "applies pro limits after checkout completion" do
      event = Stripe::Event.construct_from(
        id: "evt_checkout",
        object: "event",
        type: "checkout.session.completed",
        data: {
          object: {
            id: "cs_test",
            object: "checkout.session",
            client_reference_id: business.id.to_s,
            customer: "cus_test",
            subscription: "sub_test",
            metadata: { business_id: business.id.to_s }
          }
        }
      )
      subscription = Stripe::Subscription.construct_from(
        id: "sub_test",
        object: "subscription",
        customer: "cus_test",
        status: "active",
        items: {
          object: "list",
          data: [
            {
              id: "si_test",
              object: "subscription_item",
              current_period_start: period_start,
              current_period_end: period_end,
              price: { id: "price_pro" }
            }
          ]
        }
      )
      allow(Stripe::Subscription).to receive(:retrieve).with("sub_test").and_return(subscription)

      described_class.call(event)

      business.reload
      expect(business.plan_tier).to eq("pro")
      expect(business.subscription_status).to eq("active")
      expect(business.monthly_ai_inbox_responses_limit).to eq(0)
      expect(business.monthly_ai_content_actions_limit).to eq(100)
      expect(business.stripe_price_id).to eq("price_pro")
    end
  end
end
