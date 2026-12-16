# Verifies user identity, account-token behavior, and owned records.
require "rails_helper"

RSpec.describe User, type: :model do
  describe "associations" do
    it { is_expected.to have_one(:business) }
    it { is_expected.to have_many(:mobile_sessions).dependent(:destroy) }
  end

  describe "validations" do
    subject { build(:user) }

    it { is_expected.to validate_presence_of(:email) }
    it { is_expected.to validate_uniqueness_of(:email) }
    it { is_expected.to validate_presence_of(:provider) }
    it { is_expected.to validate_presence_of(:uid) }
    it { is_expected.to validate_uniqueness_of(:uid).scoped_to(:provider) }

    context "email provider" do
      subject { build(:user, :email_provider) }

      it { is_expected.to validate_presence_of(:password) }
      it { is_expected.to validate_length_of(:password).is_at_least(8) }
    end

    context "OAuth provider" do
      subject { build(:user, provider: "google") }

      it "does not require a password" do
        expect(subject).to be_valid
      end
    end
  end

  describe ".from_omniauth" do
    let(:auth) do
      OmniAuth::AuthHash.new(
        provider: "google",
        uid: "123456",
        info: { email: "owner@example.com", name: "Jane Doe", image: "https://example.com/avatar.png" }
      )
    end

    it "creates a new user from an OmniAuth hash" do
      expect { User.from_omniauth(auth) }.to change(User, :count).by(1)

      user = User.last
      expect(user.provider).to eq("google")
      expect(user.uid).to eq("123456")
      expect(user.email).to eq("owner@example.com")
      expect(user.name).to eq("Jane Doe")
      expect(user.avatar_url).to eq("https://example.com/avatar.png")
    end

    it "returns the existing user when provider+uid match" do
      existing = create(:user, provider: "google", uid: "123456")

      user = User.from_omniauth(auth)
      expect(user).to eq(existing)
      expect(User.count).to eq(1)
    end
  end

  describe "#confirmed?" do
    it "returns true when confirmed_at is set" do
      user = build(:user, confirmed_at: Time.current)
      expect(user).to be_confirmed
    end

    it "returns false when confirmed_at is nil" do
      user = build(:user, confirmed_at: nil)
      expect(user).not_to be_confirmed
    end
  end

  describe "#generate_confirmation_token" do
    it "sets and persists a confirmation token" do
      user = create(:user, :email_provider)
      token = user.generate_confirmation_token

      expect(token).to be_present
      expect(user.reload.confirmation_token).to eq(token)
    end
  end

  describe "#confirm!" do
    it "sets confirmed_at and clears the token" do
      user = create(:user, :email_provider, :unconfirmed)
      user.confirm!

      expect(user.reload.confirmed_at).to be_present
      expect(user.reload.confirmation_token).to be_nil
    end
  end
end
