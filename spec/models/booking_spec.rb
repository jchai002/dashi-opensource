require "rails_helper"

RSpec.describe Booking, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:bookable_resource).optional }
    it { is_expected.to belong_to(:business) }
    it { is_expected.to belong_to(:conversation).optional }
  end

  describe "validations" do
    it { is_expected.to validate_presence_of(:starts_at) }
    it { is_expected.to validate_presence_of(:ends_at) }

    it "requires ends_at after starts_at" do
      booking = build(:booking, starts_at: 1.hour.from_now, ends_at: 1.hour.ago)
      expect(booking).not_to be_valid
      expect(booking.errors[:ends_at]).to include("must be after start time")
    end

    it "rejects zero-length bookings (same start and end)" do
      time = 1.hour.from_now
      booking = build(:booking, starts_at: time, ends_at: time)
      expect(booking).not_to be_valid
      expect(booking.errors[:ends_at]).to include("must be after start time")
    end
  end

  describe "overlap validation" do
    let(:business) { create(:business) }
    let(:resource) { create(:bookable_resource, business: business) }
    let(:tomorrow_2pm) { 1.day.from_now.change(hour: 14) }

    before do
      create(:booking,
             business: business,
             bookable_resource: resource,
             starts_at: tomorrow_2pm,
             ends_at: tomorrow_2pm + 1.hour)
    end

    it "prevents overlapping confirmed bookings on the same resource" do
      overlap = build(:booking,
                      business: business,
                      bookable_resource: resource,
                      starts_at: tomorrow_2pm + 30.minutes,
                      ends_at: tomorrow_2pm + 90.minutes)
      expect(overlap).not_to be_valid
      expect(overlap.errors[:base]).to include("overlaps with an existing booking")
    end

    it "allows non-overlapping bookings on the same resource" do
      after = build(:booking,
                    business: business,
                    bookable_resource: resource,
                    starts_at: tomorrow_2pm + 1.hour,
                    ends_at: tomorrow_2pm + 2.hours)
      expect(after).to be_valid
    end

    it "allows overlapping bookings on different resources" do
      other_resource = create(:bookable_resource, business: business, name: "Other")
      overlap = build(:booking,
                      business: business,
                      bookable_resource: other_resource,
                      starts_at: tomorrow_2pm,
                      ends_at: tomorrow_2pm + 1.hour)
      expect(overlap).to be_valid
    end

    it "allows overlapping bookings when existing one is cancelled" do
      Booking.last.update!(status: :cancelled)
      overlap = build(:booking,
                      business: business,
                      bookable_resource: resource,
                      starts_at: tomorrow_2pm,
                      ends_at: tomorrow_2pm + 1.hour)
      expect(overlap).to be_valid
    end
  end

  describe "scopes" do
    let(:business) { create(:business) }
    let(:resource) { create(:bookable_resource, business: business) }

    it ".confirmed returns only confirmed bookings" do
      confirmed = create(:booking, business: business, bookable_resource: resource)
      create(:booking, :cancelled, business: business, bookable_resource: resource,
                                   starts_at: 2.days.from_now, ends_at: 2.days.from_now + 1.hour)
      expect(described_class.confirmed).to eq([confirmed])
    end

    it ".upcoming returns only future bookings" do
      future = create(:booking, business: business, bookable_resource: resource,
                                starts_at: 2.days.from_now, ends_at: 2.days.from_now + 1.hour)
      create(:booking, business: business, bookable_resource: resource,
                       starts_at: 1.day.ago, ends_at: 1.day.ago + 1.hour)
      expect(described_class.upcoming).to eq([future])
    end

    it ".for_date returns bookings for a specific date in the given timezone" do
      tz = "Pacific Time (US & Canada)"
      # Create a booking for tomorrow in Pacific time
      tomorrow = Date.tomorrow
      zone = ActiveSupport::TimeZone[tz]
      start_time = zone.parse("#{tomorrow} 14:00:00")

      booking = create(:booking, business: business, bookable_resource: resource,
                                 starts_at: start_time, ends_at: start_time + 1.hour)

      expect(described_class.for_date(tomorrow, tz)).to include(booking)
      expect(described_class.for_date(tomorrow + 2.days, tz)).not_to include(booking)
    end
  end

  describe "enum" do
    it "defines status values" do
      expect(described_class.statuses).to eq({
        "confirmed" => 0,
        "cancelled" => 1,
        "completed" => 2
      })
    end
  end
end
