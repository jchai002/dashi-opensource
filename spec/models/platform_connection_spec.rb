require "rails_helper"

RSpec.describe PlatformConnection, type: :model do
  describe "associations" do
    it { should belong_to(:business) }
  end

  describe "validations" do
    it { should validate_presence_of(:platform) }
    it { should validate_inclusion_of(:platform).in_array(%w[facebook instagram google]) }
    it { should validate_presence_of(:platform_asset_id) }
    it { should validate_presence_of(:status) }
    it { should validate_presence_of(:connection_type) }
    it { should validate_inclusion_of(:connection_type).in_array(%w[oauth manual]) }

    context "platform_asset_id uniqueness" do
      subject { create(:platform_connection, platform: "facebook", platform_asset_id: "page_abc123") }
      it { should validate_uniqueness_of(:platform_asset_id).scoped_to(:platform) }
    end
  end

  describe "scopes" do
    let!(:active) { create(:platform_connection, :facebook, status: "active") }
    let!(:inactive) { create(:platform_connection, platform: "facebook", platform_asset_id: "other_page", status: "inactive") }

    it ".active returns only active connections" do
      expect(described_class.active).to include(active)
      expect(described_class.active).not_to include(inactive)
    end

    it ".for_platform filters by platform" do
      google = create(:platform_connection, :google)
      expect(described_class.for_platform("google")).to include(google)
      expect(described_class.for_platform("google")).not_to include(active)
    end
  end

  describe "#credentials" do
    it "parses JSON credentials blob" do
      conn = build(:platform_connection, credentials_blob: { access_token: "tok123" }.to_json)
      expect(conn.credentials["access_token"]).to eq("tok123")
    end

    it "returns empty hash for blank blob" do
      conn = build(:platform_connection, credentials_blob: nil)
      expect(conn.credentials).to eq({})
    end
  end

  describe "#access_token" do
    it "returns token from credentials" do
      conn = create(:platform_connection, :facebook)
      expect(conn.access_token).to eq("test_page_token")
    end
  end

  describe "#set_as_monitored!" do
    it "sets this connection as monitored and clears siblings" do
      business = create(:business)
      conn_a = create(:platform_connection, :facebook, business: business, monitored: true)
      conn_b = create(:platform_connection, :facebook, business: business, monitored: false)

      conn_b.set_as_monitored!

      expect(conn_b.reload.monitored).to be true
      expect(conn_a.reload.monitored).to be false
    end
  end

  describe "#set_as_default_posting_target!" do
    it "sets this connection as cross-post default and clears siblings" do
      business = create(:business)
      conn_a = create(:platform_connection, :facebook, business: business, default_posting_target: true)
      conn_b = create(:platform_connection, :facebook, business: business, default_posting_target: false)

      conn_b.set_as_default_posting_target!

      expect(conn_b.reload.default_posting_target).to be true
      expect(conn_a.reload.default_posting_target).to be false
    end
  end

  describe ".promote_next_default!" do
    it "promotes next active connection when no default exists" do
      business = create(:business)
      conn = create(:platform_connection, :facebook, business: business, default_posting_target: false)

      PlatformConnection.promote_next_default!(business, "facebook")

      expect(conn.reload.default_posting_target).to be true
    end

    it "does nothing when a default already exists" do
      business = create(:business)
      existing = create(:platform_connection, :facebook, business: business, default_posting_target: true)
      other = create(:platform_connection, :facebook, business: business, default_posting_target: false)

      PlatformConnection.promote_next_default!(business, "facebook")

      expect(existing.reload.default_posting_target).to be true
      expect(other.reload.default_posting_target).to be false
    end

    it "does nothing when no active connections remain" do
      business = create(:business)
      expect { PlatformConnection.promote_next_default!(business, "facebook") }.not_to raise_error
    end
  end

  describe "#revoke!" do
    it "marks connection as revoked" do
      conn = create(:platform_connection, :facebook, monitored: true, default_posting_target: true)

      conn.revoke!

      expect(conn.reload.status).to eq("revoked")
      expect(conn.monitored).to be false
      expect(conn.default_posting_target).to be false
    end

    it "excludes revoked connections from active scope" do
      conn = create(:platform_connection, :facebook)
      conn.revoke!

      expect(PlatformConnection.active).not_to include(conn)
    end
  end

  describe "#update_access_token!" do
    it "updates access_token without clobbering other credentials" do
      conn = create(:platform_connection, :google)
      conn.update_access_token!("new_token")

      conn.reload
      expect(conn.access_token).to eq("new_token")
      expect(conn.refresh_token).to eq("test_refresh")
      expect(conn.credentials["account_id"]).to eq("accounts/123")
    end
  end
end
