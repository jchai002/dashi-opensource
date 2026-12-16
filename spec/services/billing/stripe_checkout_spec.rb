# Verifies Stripe Checkout session creation for paid Pro upgrades and hidden
# admin-only live smoke-test subscriptions.
require "rails_helper"

RSpec.describe Billing::StripeCheckout do
  let(:user) { create(:user, email: "owner@example.com") }
  let(:business) { create(:business, user: user) }

  around do |example|
    original_secret = ENV["STRIPE_SECRET_KEY"]
    original_price = ENV["STRIPE_PRO_PRICE_ID"]
    ENV["STRIPE_SECRET_KEY"] = "sk_test_valid"
    ENV["STRIPE_PRO_PRICE_ID"] = "price_pro"
    example.run
  ensure
    ENV["STRIPE_SECRET_KEY"] = original_secret
    ENV["STRIPE_PRO_PRICE_ID"] = original_price
  end

  describe ".create_session" do
    it "creates a subscription Checkout session with the default Pro price" do
      checkout_session = double(url: "https://checkout.stripe.com/session/test")
      allow(Stripe::Checkout::Session).to receive(:create).and_return(checkout_session)

      session = described_class.create_session(
        business: business,
        success_url: "https://app.example.com/billing/success",
        cancel_url: "https://app.example.com/billing"
      )

      expect(session.url).to eq("https://checkout.stripe.com/session/test")
      expect(Stripe::Checkout::Session).to have_received(:create).with(
        hash_including(
          mode: "subscription",
          client_reference_id: business.id.to_s,
          customer_email: "owner@example.com",
          line_items: [ { price: "price_pro", quantity: 1 } ],
          branding_settings: {
            background_color: "#f0eae6",
            button_color: "#E8735A"
          },
          metadata: { business_id: business.id.to_s },
          subscription_data: { metadata: { business_id: business.id.to_s } }
        )
      )
    end

    it "can create an admin smoke-test session with a hidden price" do
      checkout_session = double(url: "https://checkout.stripe.com/session/smoke")
      allow(Stripe::Checkout::Session).to receive(:create).and_return(checkout_session)

      described_class.create_session(
        business: business,
        success_url: "https://app.example.com/billing/success",
        cancel_url: "https://app.example.com/billing",
        price_id: "price_smoke",
        metadata: { smoke_test: "true", admin_user_id: "7" }
      )

      expect(Stripe::Checkout::Session).to have_received(:create).with(
        hash_including(
          line_items: [ { price: "price_smoke", quantity: 1 } ],
          metadata: { business_id: business.id.to_s, smoke_test: "true", admin_user_id: "7" },
          subscription_data: { metadata: { business_id: business.id.to_s, smoke_test: "true", admin_user_id: "7" } }
        )
      )
    end

    it "raises when the requested price is not configured" do
      expect {
        described_class.create_session(
          business: business,
          success_url: "https://app.example.com/billing/success",
          cancel_url: "https://app.example.com/billing",
          price_id: "price_dummy_smoke_test"
        )
      }.to raise_error(described_class::NotConfigured)
    end
  end
end
