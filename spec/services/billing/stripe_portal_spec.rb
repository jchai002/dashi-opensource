# Verifies Stripe Customer Portal session creation for subscription management.
require "rails_helper"

RSpec.describe Billing::StripePortal do
  around do |example|
    original_secret = ENV["STRIPE_SECRET_KEY"]
    original_configuration = ENV["STRIPE_PORTAL_CONFIGURATION_ID"]
    ENV["STRIPE_SECRET_KEY"] = "sk_test_valid"
    ENV["STRIPE_PORTAL_CONFIGURATION_ID"] = nil
    example.run
  ensure
    ENV["STRIPE_SECRET_KEY"] = original_secret
    ENV["STRIPE_PORTAL_CONFIGURATION_ID"] = original_configuration
  end

  describe ".create_session" do
    let(:business) { create(:business, stripe_customer_id: "cus_test") }

    it "creates a Stripe Customer Portal session" do
      portal_session = double(url: "https://billing.stripe.com/session/test")
      allow(Stripe::BillingPortal::Session).to receive(:create)
        .with({ customer: "cus_test", return_url: "https://dev.example.com/billing" })
        .and_return(portal_session)

      session = described_class.create_session(
        business: business,
        return_url: "https://dev.example.com/billing"
      )

      expect(session.url).to eq("https://billing.stripe.com/session/test")
    end

    it "uses the configured portal configuration when present" do
      ENV["STRIPE_PORTAL_CONFIGURATION_ID"] = "bpc_test"
      portal_session = double(url: "https://billing.stripe.com/session/test")
      allow(Stripe::BillingPortal::Session).to receive(:create)
        .with({ customer: "cus_test", return_url: "https://dev.example.com/billing", configuration: "bpc_test" })
        .and_return(portal_session)

      session = described_class.create_session(
        business: business,
        return_url: "https://dev.example.com/billing"
      )

      expect(session.url).to eq("https://billing.stripe.com/session/test")
    end

    it "ignores dummy portal configuration IDs" do
      ENV["STRIPE_PORTAL_CONFIGURATION_ID"] = "bpc_dummy"
      portal_session = double(url: "https://billing.stripe.com/session/test")
      allow(Stripe::BillingPortal::Session).to receive(:create)
        .with({ customer: "cus_test", return_url: "https://dev.example.com/billing" })
        .and_return(portal_session)

      session = described_class.create_session(
        business: business,
        return_url: "https://dev.example.com/billing"
      )

      expect(session.url).to eq("https://billing.stripe.com/session/test")
    end

    it "raises when Stripe is not configured" do
      ENV["STRIPE_SECRET_KEY"] = "sk_test_dummy"

      expect {
        described_class.create_session(
          business: business,
          return_url: "https://dev.example.com/billing"
        )
      }.to raise_error(described_class::NotConfigured)
    end

    it "raises when the business does not have a Stripe customer" do
      business.update!(stripe_customer_id: nil)

      expect {
        described_class.create_session(
          business: business,
          return_url: "https://dev.example.com/billing"
        )
      }.to raise_error(described_class::MissingCustomer)
    end
  end
end
