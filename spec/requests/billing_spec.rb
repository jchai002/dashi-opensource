# Verifies the owner billing page and Stripe Checkout handoff behavior.
require "rails_helper"

RSpec.describe "Billing", type: :request do
  let(:user) { create(:user) }
  let!(:business) { create(:business, user: user) }

  before { sign_in(user) }

  describe "GET /billing" do
    it "renders the usage and billing title plus Stripe checkout form outside Turbo" do
      get billing_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Usage and billing")
      expect(response.body).to include('action="/billing/checkout"')
      expect(response.body).to include('data-turbo="false"')
      expect(response.body).not_to include('action="/billing/smoke_test_checkout"')
      expect(response.body).not_to include("Live payment smoke test")
    end

    it "uses the infinity symbol for unlimited usage limits" do
      business.update!(
        plan_tier: "pro",
        subscription_status: "active",
        monthly_ai_inbox_responses_limit: 0,
        monthly_ai_content_actions_limit: 100,
        ai_inbox_fair_use_limit: 5_000
      )

      get billing_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("0 / ∞")
      expect(response.body).to include("0 / 100")
    end

    it "renders the Stripe portal form outside Turbo for Stripe customers" do
      business.update!(
        plan_tier: "pro",
        subscription_status: "active",
        stripe_customer_id: "cus_test"
      )

      get billing_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('action="/billing/portal"')
      expect(response.body).to include('data-turbo="false"')
      expect(response.body).to include("Manage billing")
    end

    it "redirects signed-in users who do not have a business profile" do
      user_without_business = create(:user)
      sign_in(user_without_business)
      user_without_business.reload.business&.destroy!

      get billing_path

      expect(response).to redirect_to(root_path)
      expect(flash[:alert]).to eq("Create a business profile before managing billing.")
    end

    it "shows the live smoke-test checkout only while admin impersonating" do
      admin = create(:user, admin: true)
      sign_in(admin)
      post admin_impersonate_path(user)

      get billing_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Live payment smoke test")
      expect(response.body).to include('action="/billing/smoke_test_checkout"')
    end
  end

  describe "POST /billing/checkout" do
    it "does not create a second checkout session for an active Pro account" do
      business.update!(plan_tier: "pro", subscription_status: "active")
      expect(Billing::StripeCheckout).not_to receive(:create_session)

      post checkout_billing_path

      expect(response).to redirect_to(billing_path)
      expect(flash[:notice]).to eq("You are already on Pro.")
    end
  end

  describe "POST /billing/smoke_test_checkout" do
    around do |example|
      original_price = ENV["STRIPE_SMOKE_TEST_PRICE_ID"]
      ENV["STRIPE_SMOKE_TEST_PRICE_ID"] = "price_smoke"
      example.run
    ensure
      ENV["STRIPE_SMOKE_TEST_PRICE_ID"] = original_price
    end

    it "rejects normal signed-in users" do
      expect(Billing::StripeCheckout).not_to receive(:create_session)

      post smoke_test_checkout_billing_path

      expect(response).to redirect_to(billing_path)
      expect(flash[:alert]).to eq("Not authorized.")
    end

    it "redirects impersonating admins to the hidden Stripe Checkout session" do
      admin = create(:user, admin: true)
      sign_in(admin)
      post admin_impersonate_path(user)
      checkout_session = double(url: "https://checkout.stripe.com/session/smoke")
      allow(Billing::StripeCheckout).to receive(:create_session)
        .with(
          business: business,
          success_url: success_billing_url,
          cancel_url: billing_url,
          price_id: "price_smoke",
          metadata: {
            smoke_test: "true",
            admin_user_id: admin.id.to_s
          }
        )
        .and_return(checkout_session)

      post smoke_test_checkout_billing_path

      expect(response).to redirect_to("https://checkout.stripe.com/session/smoke")
    end
  end

  describe "POST /billing/portal" do
    it "redirects to the Stripe customer portal" do
      business.update!(
        plan_tier: "pro",
        subscription_status: "active",
        stripe_customer_id: "cus_test"
      )
      portal_session = double(url: "https://billing.stripe.com/session/test")
      allow(Billing::StripePortal).to receive(:create_session)
        .with(business: business, return_url: billing_url)
        .and_return(portal_session)

      post portal_billing_path

      expect(response).to redirect_to("https://billing.stripe.com/session/test")
    end

    it "shows an error when the business has no Stripe customer" do
      allow(Billing::StripePortal).to receive(:create_session)
        .and_raise(Billing::StripePortal::MissingCustomer)

      post portal_billing_path

      expect(response).to redirect_to(billing_path)
      expect(flash[:alert]).to eq("Stripe billing is not available for this account yet.")
    end
  end
end
