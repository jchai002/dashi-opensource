# Verifies business profile, onboarding, notification, and platform behavior.
require "rails_helper"

RSpec.describe Business, type: :model do
  describe "associations" do
    it { should have_many(:conversations).dependent(:destroy) }
    it { should have_many(:platform_connections).dependent(:destroy) }
    it { should have_many(:billing_usage_events).dependent(:destroy) }
  end

  describe "validations" do
    it { should validate_presence_of(:name) }
    it { should validate_uniqueness_of(:notification_address).allow_blank }

    it "allows legacy notification_address to be blank" do
      business = build(:business, notification_address: nil)

      expect(business).to be_valid
    end
  end

  describe "defaults" do
    let(:business) { Business.new(name: "Test", notification_address: "+1234") }

    it "defaults preferred_language to en" do
      expect(business.preferred_language).to eq("en")
    end

    it "defaults notification_channel to whatsapp" do
      expect(business.notification_channel).to eq("whatsapp")
    end

    it "defaults to free billing limits" do
      expect(business.plan_tier).to eq("free")
      expect(business.monthly_ai_inbox_responses_limit).to eq(50)
      expect(business.monthly_ai_content_actions_limit).to eq(5)
    end
  end

  describe "monthly billing usage" do
    let(:business) { create(:business) }

    it "returns nil remaining for unlimited inbox responses" do
      business.update!(monthly_ai_inbox_responses_limit: 0, ai_inbox_fair_use_override: true)
      expect(business.billing_remaining(:inbox_response)).to be_nil
    end

    it "returns full monthly inbox limit when unused" do
      expect(business.billing_remaining(:inbox_response)).to eq(50)
    end

    it "subtracts billing usage events in the current period" do
      3.times { create(:billing_usage_event, business: business, category: "inbox_response") }
      expect(business.billing_remaining(:inbox_response)).to eq(47)
    end

    it "combines base and extra content action limits" do
      business.update!(monthly_ai_content_actions_limit: 5, monthly_ai_content_actions_extra: 2)
      6.times { create(:billing_usage_event, business: business, category: "content_action") }
      expect(business.billing_remaining(:content_action)).to eq(1)
    end

    it "applies pro defaults when limits are not manually overridden" do
      business.update!(plan_tier: "pro")
      business.apply_plan_defaults_for_tier

      expect(business.monthly_ai_inbox_responses_limit).to eq(0)
      expect(business.monthly_ai_content_actions_limit).to eq(100)
      expect(business.ai_inbox_fair_use_limit).to eq(5_000)
    end
  end

  describe "#update_from_stripe_subscription!" do
    let(:business) { create(:business) }
    let(:period_start) { Time.zone.parse("2026-07-24 08:00:00").to_i }
    let(:period_end) { Time.zone.parse("2026-08-24 08:00:00").to_i }

    it "applies pro defaults from a Stripe subscription with item-level period fields" do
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

      business.update_from_stripe_subscription!(subscription)

      expect(business.plan_tier).to eq("pro")
      expect(business.subscription_status).to eq("active")
      expect(business.monthly_ai_inbox_responses_limit).to eq(0)
      expect(business.monthly_ai_content_actions_limit).to eq(100)
      expect(business.ai_inbox_fair_use_limit).to eq(5_000)
      expect(business.stripe_customer_id).to eq("cus_test")
      expect(business.stripe_subscription_id).to eq("sub_test")
      expect(business.stripe_price_id).to eq("price_pro")
      expect(business.billing_period_started_at).to eq(Time.zone.at(period_start))
      expect(business.billing_period_ends_at).to eq(Time.zone.at(period_end))
    end
  end

  describe "#time_zone_object" do
    it "returns the correct ActiveSupport::TimeZone" do
      business = build(:business, timezone: "Pacific Time (US & Canada)")
      expect(business.time_zone_object).to eq(ActiveSupport::TimeZone["Pacific Time (US & Canada)"])
    end

    it "falls back to UTC when timezone is blank" do
      business = build(:business, timezone: nil)
      expect(business.time_zone_object).to eq(ActiveSupport::TimeZone["UTC"])
    end

    it "falls back to UTC when timezone is invalid" do
      business = build(:business)
      business.timezone = "Not/A/Real/Timezone"
      expect(business.time_zone_object).to eq(ActiveSupport::TimeZone["UTC"])
    end
  end

  describe "#contact_info_saved?" do
    it "returns true when an SMS number is saved" do
      business = build(:business, sms_number: "+14155551234", whatsapp_number: nil, telegram_chat_id: nil)

      expect(business.contact_info_saved?).to be true
    end

    it "returns true when a WhatsApp number is saved" do
      business = build(:business, sms_number: nil, whatsapp_number: "+14155551234", telegram_chat_id: nil)

      expect(business.contact_info_saved?).to be true
    end

    it "returns true when Telegram is linked" do
      business = build(:business, sms_number: nil, whatsapp_number: nil, telegram_chat_id: 123456)

      expect(business.contact_info_saved?).to be true
    end

    it "returns false when no contact route is saved" do
      business = build(:business, sms_number: nil, whatsapp_number: nil, telegram_chat_id: nil)

      expect(business.contact_info_saved?).to be false
    end
  end

  describe "#content_onboarding_complete?" do
    it "returns true when onboarding was explicitly completed" do
      business = build(:business, onboarded_at: Time.current, knowledge_base: nil)

      expect(business).to be_content_onboarding_complete
    end

    it "returns true for legacy businesses with a populated knowledge base" do
      business = build(:business, onboarded_at: nil, knowledge_base: "A" * 101)

      expect(business).to be_content_onboarding_complete
    end

    it "does not depend on notification setup" do
      business = build(
        :business,
        onboarded_at: nil,
        knowledge_base: "A" * 101,
        sms_number: nil,
        whatsapp_number: nil,
        telegram_chat_id: nil
      )

      expect(business).to be_content_onboarding_complete
      expect(business.contact_info_saved?).to be false
    end

    it "returns false when neither onboarded_at nor enough knowledge base exists" do
      business = build(:business, onboarded_at: nil, knowledge_base: "Too short")

      expect(business).not_to be_content_onboarding_complete
    end
  end

  describe "platform connection finders" do
    let(:business) { create(:business, :with_facebook) }

    it "#facebook_connection returns the active Facebook connection" do
      expect(business.facebook_connection).to be_present
      expect(business.facebook_connection.platform).to eq("facebook")
    end

    it "#facebook_connected? returns true when connected" do
      expect(business.facebook_connected?).to be true
    end

    it "#facebook_connected? returns false when not connected" do
      business = create(:business)
      expect(business.facebook_connected?).to be false
    end
  end
end
