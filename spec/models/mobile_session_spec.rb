# Verifies secure mobile session token storage, lookup, and revocation behavior.
require "rails_helper"

RSpec.describe MobileSession, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:user) }
  end

  describe "validations" do
    subject { build(:mobile_session) }

    it { is_expected.to validate_presence_of(:token_digest) }
    it { is_expected.to validate_uniqueness_of(:token_digest) }
  end

  describe ".generate_for!" do
    let(:user) { create(:user) }

    it "returns a persisted session and raw token while storing only the digest" do
      session, raw_token = described_class.generate_for!(
        user: user,
        device_name: "Example Owner's iPhone",
        user_agent: "DashiMobile/1.0"
      )

      expect(session).to be_persisted
      expect(raw_token).to be_present
      expect(session.user).to eq(user)
      expect(session.device_name).to eq("Example Owner's iPhone")
      expect(session.user_agent).to eq("DashiMobile/1.0")
      expect(session.token_digest).to eq(described_class.digest_token(raw_token))
      expect(session.token_digest).not_to eq(raw_token)
      expect(session.last_used_at).to be_present
    end
  end

  describe ".find_by_raw_token" do
    it "finds an active session by the raw bearer token" do
      session, raw_token = described_class.generate_for!(user: create(:user))

      expect(described_class.find_by_raw_token(raw_token)).to eq(session)
    end

    it "does not find blank, invalid, or revoked tokens" do
      session, raw_token = described_class.generate_for!(user: create(:user))
      session.revoke!

      expect(described_class.find_by_raw_token(nil)).to be_nil
      expect(described_class.find_by_raw_token("not-a-real-token")).to be_nil
      expect(described_class.find_by_raw_token(raw_token)).to be_nil
    end
  end

  describe "#revoke!" do
    it "marks the session inactive" do
      session = create(:mobile_session)

      expect { session.revoke! }
        .to change { session.reload.revoked_at }
        .from(nil)

      expect(session).not_to be_active
    end
  end

  describe "#touch_used!" do
    it "updates last_used_at" do
      session = create(:mobile_session, last_used_at: 1.day.ago)
      previous_last_used_at = session.last_used_at

      session.touch_used!

      expect(session.reload.last_used_at).to be > previous_last_used_at
    end
  end
end
