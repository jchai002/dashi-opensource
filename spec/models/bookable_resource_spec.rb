require "rails_helper"

RSpec.describe BookableResource, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:business) }
    it { is_expected.to have_many(:bookings) }
  end

  describe "validations" do
    subject { build(:bookable_resource) }

    it { is_expected.to validate_presence_of(:name) }

    it "enforces case-insensitive uniqueness within a business" do
      business = create(:business)
      create(:bookable_resource, business: business, name: "Tammy")
      duplicate = build(:bookable_resource, business: business, name: "tammy")
      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:name]).to include("has already been taken")
    end

    it "allows same name across different businesses" do
      create(:bookable_resource, name: "Tammy")
      other = build(:bookable_resource, name: "Tammy")
      expect(other).to be_valid
    end
  end

  describe "scopes" do
    it ".active returns only active resources" do
      active = create(:bookable_resource, active: true)
      create(:bookable_resource, active: false)
      expect(described_class.active).to eq([active])
    end
  end

  describe "#future_bookings" do
    it "returns only confirmed future bookings" do
      resource = create(:bookable_resource)
      future = create(:booking, bookable_resource: resource, business: resource.business,
                                starts_at: 2.days.from_now, ends_at: 2.days.from_now + 1.hour)
      create(:booking, :cancelled, bookable_resource: resource, business: resource.business,
                                   starts_at: 3.days.from_now, ends_at: 3.days.from_now + 1.hour)
      create(:booking, bookable_resource: resource, business: resource.business,
                       starts_at: 1.day.ago, ends_at: 1.day.ago + 1.hour)

      expect(resource.future_bookings).to eq([future])
    end
  end
end
