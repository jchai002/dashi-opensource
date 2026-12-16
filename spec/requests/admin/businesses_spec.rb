# Verifies admin editing of per-business billing limits and Stripe metadata.
require "rails_helper"

RSpec.describe "Admin::Businesses", type: :request do
  let(:admin) { create(:user, admin: true) }
  let(:owner) { create(:user) }
  let!(:business) { create(:business, user: owner) }

  before { sign_in(admin) }

  describe "PATCH /admin/businesses/:id" do
    it "does not mark limits overridden when only Stripe metadata changes" do
      patch admin_business_path(business),
        params: {
          business: {
            stripe_customer_id: "cus_test",
            stripe_subscription_id: "sub_test",
            stripe_price_id: "price_test"
          }
        }

      expect(response).to redirect_to(admin_business_path(business))
      business.reload
      expect(business.billing_limits_overridden).to be(false)
      expect(business.stripe_customer_id).to eq("cus_test")
      expect(business.stripe_subscription_id).to eq("sub_test")
      expect(business.stripe_price_id).to eq("price_test")
    end

    it "marks limits overridden when an admin changes a usage limit" do
      patch admin_business_path(business),
        params: {
          business: {
            monthly_ai_content_actions_limit: 25
          }
        }

      expect(response).to redirect_to(admin_business_path(business))
      business.reload
      expect(business.billing_limits_overridden).to be(true)
      expect(business.monthly_ai_content_actions_limit).to eq(25)
    end

    it "can reset limits to the selected plan defaults" do
      business.update!(
        billing_limits_overridden: true,
        monthly_ai_inbox_responses_limit: 12,
        monthly_ai_content_actions_limit: 34
      )

      patch admin_business_path(business),
        params: {
          business: {
            plan_tier: "pro",
            apply_plan_defaults: "1"
          }
        }

      expect(response).to redirect_to(admin_business_path(business))
      business.reload
      expect(business.billing_limits_overridden).to be(false)
      expect(business.monthly_ai_inbox_responses_limit).to eq(0)
      expect(business.monthly_ai_content_actions_limit).to eq(100)
      expect(business.ai_inbox_fair_use_limit).to eq(5_000)
    end
  end
end
