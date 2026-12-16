# Verifies one-time mobile OAuth code storage, expiry, and redemption behavior.
require "rails_helper"

RSpec.describe MobileOauthExchange, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:user) }
  end

  describe "validations" do
    subject { build(:mobile_oauth_exchange) }

    it { is_expected.to validate_presence_of(:code_digest) }
    it { is_expected.to validate_uniqueness_of(:code_digest) }
    it { is_expected.to validate_presence_of(:provider) }
    it { is_expected.to validate_presence_of(:redirect_uri) }
    it { is_expected.to validate_presence_of(:expires_at) }
  end

  describe ".generate_for!" do
    it "returns a raw code while storing only its digest" do
      exchange, raw_code = described_class.generate_for!(
        user: create(:user),
        provider: "google",
        redirect_uri: "dashi://oauth/callback",
        device_name: "Example Owner's iPhone",
        user_agent: "DashiMobile/1.0"
      )

      expect(raw_code).to be_present
      expect(exchange.code_digest).to eq(described_class.digest_code(raw_code))
      expect(exchange.code_digest).not_to eq(raw_code)
      expect(exchange.provider).to eq("google")
      expect(exchange.expires_at).to be > Time.current
    end
  end

  describe ".find_redeemable" do
    it "finds only unconsumed and unexpired codes" do
      exchange, raw_code = described_class.generate_for!(
        user: create(:user),
        provider: "google",
        redirect_uri: "dashi://oauth/callback"
      )

      expect(described_class.find_redeemable(raw_code)).to eq(exchange)

      exchange.update!(consumed_at: Time.current)
      expect(described_class.find_redeemable(raw_code)).to be_nil

      expired_code = "expired-code"
      create(:mobile_oauth_exchange, :expired, code_digest: described_class.digest_code(expired_code))
      expect(described_class.find_redeemable(expired_code)).to be_nil
    end
  end

  describe "#redeem!" do
    it "creates a mobile session and consumes the exchange" do
      exchange, _raw_code = described_class.generate_for!(
        user: create(:user),
        provider: "google",
        redirect_uri: "dashi://oauth/callback",
        device_name: "iPhone"
      )

      mobile_session, raw_token = exchange.redeem!(user_agent: "DashiMobile/1.0")

      expect(raw_token).to be_present
      expect(mobile_session).to be_persisted
      expect(mobile_session.device_name).to eq("iPhone")
      expect(mobile_session.user_agent).to eq("DashiMobile/1.0")
      expect(exchange.reload.consumed_at).to be_present
      expect(exchange.redeem!).to be_nil
    end
  end
end
