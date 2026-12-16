require "rails_helper"

RSpec.describe BookingOperations do
  let(:business) { create(:business, timezone: "America/Los_Angeles") }
  let(:zone) { ActiveSupport::TimeZone["America/Los_Angeles"] }
  let(:ops) { described_class.new(business) }

  let!(:resource) { create(:bookable_resource, :nail_tech, business: business) }

  # ── resolve_resource ───────────────────────────────────────────────────

  describe "#resolve_resource" do
    it "returns exact name match (case-insensitive)" do
      result = ops.resolve_resource("tammy")
      expect(result).to eq(resource)
    end

    it "returns partial name match" do
      result = ops.resolve_resource("tam")
      expect(result).to eq(resource)
    end

    it "auto-assigns first available resource when name is nil" do
      result = ops.resolve_resource(nil)
      expect(result).to eq(resource)
    end

    it "auto-assigns first available resource that has no conflict at given time" do
      start_time = zone.parse("2026-04-10 14:00")
      # Book the first resource so it's unavailable
      create(:booking, business: business, bookable_resource: resource,
             starts_at: start_time, ends_at: start_time + 1.hour)

      other = create(:bookable_resource, :table, business: business)
      result = ops.resolve_resource(nil, start_time)
      expect(result).to eq(other)
    end

    it "returns nil when no resources exist" do
      resource.destroy!
      result = ops.resolve_resource("anything")
      expect(result).to be_nil
    end

    it "returns first resource when name is nil and start_time is nil" do
      result = ops.resolve_resource(nil, nil)
      expect(result).to eq(resource)
    end
  end

  # ── check_availability ─────────────────────────────────────────────────

  describe "#check_availability" do
    let(:start_time) { zone.parse("2026-04-10 14:00") }
    let(:end_time) { zone.parse("2026-04-10 15:00") }

    it "returns no conflict when the slot is free" do
      result = ops.check_availability(resource, start_time, end_time)

      expect(result[:conflict]).to be false
      expect(result[:booking]).to be_nil
      expect(result[:alternatives]).to be_empty
    end

    it "returns conflict with alternatives when another resource is free" do
      conflicting = create(:booking, business: business, bookable_resource: resource,
                           customer_name: "Existing",
                           starts_at: start_time, ends_at: end_time)
      other = create(:bookable_resource, :table, business: business)

      result = ops.check_availability(resource, start_time, end_time)

      expect(result[:conflict]).to be true
      expect(result[:booking]).to eq(conflicting)
      expect(result[:alternatives]).to include(other)
    end

    it "returns conflict with no alternatives when all resources are booked" do
      create(:booking, business: business, bookable_resource: resource,
             customer_name: "Existing",
             starts_at: start_time, ends_at: end_time)

      result = ops.check_availability(resource, start_time, end_time)

      expect(result[:conflict]).to be true
      expect(result[:alternatives]).to be_empty
    end

    it "excludes a booking by id with exclude_id" do
      booking = create(:booking, business: business, bookable_resource: resource,
                       customer_name: "Self",
                       starts_at: start_time, ends_at: end_time)

      result = ops.check_availability(resource, start_time, end_time, exclude_id: booking.id)

      expect(result[:conflict]).to be false
    end
  end

  # ── find_booking ───────────────────────────────────────────────────────

  describe "#find_booking" do
    let(:start_time) { zone.parse("2026-04-10 14:00") }

    it "finds a matching booking by name and approximate time" do
      booking = create(:booking, business: business, bookable_resource: resource,
                       customer_name: "Alice Johnson",
                       starts_at: start_time, ends_at: start_time + 1.hour)

      result = ops.find_booking("alice", start_time)
      expect(result).to eq(booking)
    end

    it "returns nil when no booking matches" do
      result = ops.find_booking("nobody", start_time)
      expect(result).to be_nil
    end
  end

  # ── find_customer_bookings ─────────────────────────────────────────────

  describe "#find_customer_bookings" do
    let!(:future_booking) do
      create(:booking, business: business, bookable_resource: resource,
             customer_name: "Alice",
             starts_at: 2.days.from_now.beginning_of_hour,
             ends_at: 2.days.from_now.beginning_of_hour + 1.hour)
    end

    let!(:cancelled_booking) do
      create(:booking, :cancelled, business: business, bookable_resource: resource,
             customer_name: "Alice",
             starts_at: 3.days.from_now.beginning_of_hour,
             ends_at: 3.days.from_now.beginning_of_hour + 1.hour)
    end

    it "finds bookings by customer name" do
      results = ops.find_customer_bookings("Alice")
      expect(results).to include(future_booking)
    end

    it "filters by confirmed status" do
      results = ops.find_customer_bookings("Alice", status: "confirmed")
      expect(results).to include(future_booking)
      expect(results).not_to include(cancelled_booking)
    end

    it "filters by cancelled status" do
      results = ops.find_customer_bookings("Alice", status: "cancelled")
      expect(results).to include(cancelled_booking)
      expect(results).not_to include(future_booking)
    end

    it "returns all statuses when status is 'all'" do
      results = ops.find_customer_bookings("Alice", status: "all")
      expect(results).to include(future_booking, cancelled_booking)
    end

    it "excludes past bookings when future_only is true" do
      past = create(:booking, business: business, bookable_resource: resource,
                    customer_name: "Alice",
                    starts_at: 2.days.ago, ends_at: 2.days.ago + 1.hour)

      results = ops.find_customer_bookings("Alice", future_only: true)
      expect(results).not_to include(past)
    end

    it "includes past bookings when future_only is false" do
      past = create(:booking, business: business, bookable_resource: resource,
                    customer_name: "Alice",
                    starts_at: 2.days.ago, ends_at: 2.days.ago + 1.hour)

      results = ops.find_customer_bookings("Alice", future_only: false)
      expect(results).to include(past)
    end

    it "returns all bookings when customer_name is nil" do
      other = create(:booking, business: business, bookable_resource: resource,
                     customer_name: "Bob",
                     starts_at: 4.days.from_now.beginning_of_hour,
                     ends_at: 4.days.from_now.beginning_of_hour + 1.hour)

      results = ops.find_customer_bookings(nil)
      expect(results).to include(future_booking, cancelled_booking, other)
    end
  end

  # ── parse_times ────────────────────────────────────────────────────────

  describe "#parse_times" do
    it "parses date and start/end time strings into UTC" do
      start_time, end_time = ops.parse_times("2026-04-10", "14:00", end_str: "15:30")

      expected_start = zone.parse("2026-04-10 14:00").utc
      expected_end = zone.parse("2026-04-10 15:30").utc
      expect(start_time).to eq(expected_start)
      expect(end_time).to eq(expected_end)
    end

    it "uses resource default duration when end_str is blank" do
      start_time, end_time = ops.parse_times("2026-04-10", "14:00", resource: resource)

      expected_start = zone.parse("2026-04-10 14:00").utc
      expected_end = zone.parse("2026-04-10 15:00").utc  # 60 min default from :nail_tech
      expect(start_time).to eq(expected_start)
      expect(end_time).to eq(expected_end)
    end

    it "falls back to 60 minutes when no resource and no end_str" do
      start_time, end_time = ops.parse_times("2026-04-10", "14:00")

      expected_start = zone.parse("2026-04-10 14:00").utc
      expected_end = zone.parse("2026-04-10 15:00").utc
      expect(start_time).to eq(expected_start)
      expect(end_time).to eq(expected_end)
    end

    it "returns [nil, nil] when date_str is blank" do
      result = ops.parse_times(nil, "14:00")
      expect(result).to eq([nil, nil])
    end

    it "returns [nil, nil] when start_str is blank" do
      result = ops.parse_times("2026-04-10", nil)
      expect(result).to eq([nil, nil])
    end

    it "returns [nil, nil] on invalid date" do
      result = ops.parse_times("not-a-date", "14:00")
      expect(result).to eq([nil, nil])
    end
  end

  # ── create! ────────────────────────────────────────────────────────────

  describe "#create!" do
    let(:start_time) { zone.parse("2026-04-10 14:00").utc }
    let(:end_time) { zone.parse("2026-04-10 15:00").utc }

    it "creates a confirmed booking" do
      booking = ops.create!(
        customer_name: "Alice",
        start_time: start_time,
        end_time: end_time,
        resource: resource,
        contact: "510-555-0000",
        notes: "Gel manicure"
      )

      expect(booking).to be_persisted
      expect(booking.status).to eq("confirmed")
      expect(booking.customer_name).to eq("Alice")
      expect(booking.bookable_resource).to eq(resource)
      expect(booking.customer_contact).to eq("510-555-0000")
      expect(booking.notes).to eq("Gel manicure")
      expect(booking.booked_by).to eq("ai")
    end

    it "raises ConflictError when the slot overlaps an existing booking" do
      create(:booking, business: business, bookable_resource: resource,
             customer_name: "Existing",
             starts_at: start_time, ends_at: end_time)

      expect {
        ops.create!(customer_name: "Alice", start_time: start_time,
                    end_time: end_time, resource: resource)
      }.to raise_error(BookingOperations::ConflictError) { |e|
        expect(e.conflicting_booking.customer_name).to eq("Existing")
        expect(e.alternatives).to be_an(Array)
      }
    end

    it "associates conversation when provided" do
      conversation = create(:conversation, business: business)
      booking = ops.create!(
        customer_name: "Alice",
        start_time: start_time,
        end_time: end_time,
        conversation: conversation
      )

      expect(booking.conversation).to eq(conversation)
    end
  end

  # ── cancel! ────────────────────────────────────────────────────────────

  describe "#cancel!" do
    it "cancels the booking and returns it" do
      booking = create(:booking, business: business, bookable_resource: resource)

      result = ops.cancel!(booking)

      expect(result).to eq(booking)
      expect(booking.reload.status).to eq("cancelled")
    end

    it "returns nil when booking is nil" do
      result = ops.cancel!(nil)
      expect(result).to be_nil
    end
  end

  # ── update! ────────────────────────────────────────────────────────────

  describe "#update!" do
    let(:start_time) { zone.parse("2026-04-10 14:00").utc }
    let(:end_time) { zone.parse("2026-04-10 15:00").utc }

    let!(:booking) do
      create(:booking, business: business, bookable_resource: resource,
             customer_name: "Alice", notes: "Original notes",
             starts_at: start_time, ends_at: end_time)
    end

    it "updates field changes without checking availability" do
      result = ops.update!(booking, { customer_name: "Alice B.", notes: "Updated notes" })

      expect(result.customer_name).to eq("Alice B.")
      expect(result.notes).to eq("Updated notes")
    end

    it "reschedules when time changes are provided" do
      new_start = zone.parse("2026-04-11 10:00").utc
      new_end = zone.parse("2026-04-11 11:00").utc

      result = ops.update!(booking, { starts_at: new_start, ends_at: new_end })

      expect(result.starts_at).to eq(new_start)
      expect(result.ends_at).to eq(new_end)
    end

    it "raises ConflictError when rescheduled time overlaps another booking" do
      new_start = zone.parse("2026-04-11 10:00").utc
      new_end = zone.parse("2026-04-11 11:00").utc

      create(:booking, business: business, bookable_resource: resource,
             customer_name: "Bob",
             starts_at: new_start, ends_at: new_end)

      expect {
        ops.update!(booking, { starts_at: new_start, ends_at: new_end })
      }.to raise_error(BookingOperations::ConflictError) { |e|
        expect(e.conflicting_booking.customer_name).to eq("Bob")
      }
    end
  end

  # ── restore! ───────────────────────────────────────────────────────────

  describe "#restore!" do
    let(:start_time) { zone.parse("2026-04-10 14:00").utc }
    let(:end_time) { zone.parse("2026-04-10 15:00").utc }

    it "restores a cancelled booking to confirmed" do
      booking = create(:booking, :cancelled, business: business, bookable_resource: resource,
                       starts_at: start_time, ends_at: end_time)

      result = ops.restore!(booking)

      expect(result.status).to eq("confirmed")
    end

    it "raises ConflictError when the slot is now taken" do
      booking = create(:booking, :cancelled, business: business, bookable_resource: resource,
                       customer_name: "Alice",
                       starts_at: start_time, ends_at: end_time)

      create(:booking, business: business, bookable_resource: resource,
             customer_name: "Bob",
             starts_at: start_time, ends_at: end_time)

      expect {
        ops.restore!(booking)
      }.to raise_error(BookingOperations::ConflictError) { |e|
        expect(e.conflicting_booking.customer_name).to eq("Bob")
      }
    end
  end

  # ── format_booking ─────────────────────────────────────────────────────

  describe "#format_booking" do
    it "includes customer name, resource, and formatted time" do
      start_time = zone.parse("2026-04-10 14:00")
      booking = create(:booking, business: business, bookable_resource: resource,
                       customer_name: "Alice",
                       starts_at: start_time, ends_at: start_time + 1.hour)

      result = ops.format_booking(booking)

      expect(result).to include("Alice")
      expect(result).to include("Tammy")
      expect(result).to include("2:00 PM")
      expect(result).to include("Apr 10")
    end

    it "includes contact info when present" do
      booking = create(:booking, :with_contact, business: business, bookable_resource: resource,
                       customer_name: "Alice",
                       starts_at: 1.day.from_now, ends_at: 1.day.from_now + 1.hour)

      result = ops.format_booking(booking)
      expect(result).to include("510-555-1234")
    end

    it "includes notes when present" do
      booking = create(:booking, business: business, bookable_resource: resource,
                       customer_name: "Alice", notes: "Gel manicure",
                       starts_at: 1.day.from_now, ends_at: 1.day.from_now + 1.hour)

      result = ops.format_booking(booking)
      expect(result).to include("Gel manicure")
    end

    it "includes [CANCELLED] for cancelled bookings" do
      booking = create(:booking, :cancelled, business: business, bookable_resource: resource,
                       customer_name: "Alice",
                       starts_at: 1.day.from_now, ends_at: 1.day.from_now + 1.hour)

      result = ops.format_booking(booking)
      expect(result).to include("[CANCELLED]")
    end

    it "shows 'Unassigned' when resource is nil" do
      booking = create(:booking, :generic, business: business,
                       customer_name: "Alice",
                       starts_at: 1.day.from_now, ends_at: 1.day.from_now + 1.hour)

      result = ops.format_booking(booking)
      expect(result).to include("Unassigned")
    end
  end
end
