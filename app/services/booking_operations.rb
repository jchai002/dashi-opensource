# Centralized booking operations used by Brain (customer-facing, dry-run),
# OperationsAgentService (owner-facing, immediate), and PostResponseJob (post-approval).
#
# Query methods (resolve_resource, check_availability, find_booking, etc.) are
# used by all callers. Mutation methods (create!, cancel!, update!, restore!)
# check availability internally and raise ConflictError on overlap.
#
# Brain only calls query methods and stores params for later execution.
# DashiAgent and PostResponseJob call both query and mutation methods.
class BookingOperations
  # Raised when a booking action fails due to time slot conflict.
  # Carries the conflicting booking and available alternatives for the caller
  # to present to the user or handle as needed.
  class ConflictError < StandardError
    attr_reader :conflicting_booking, :alternatives

    def initialize(msg, conflicting_booking: nil, alternatives: [])
      @conflicting_booking = conflicting_booking
      @alternatives = alternatives
      super(msg)
    end
  end

  # Shared tool schema referenced by both Brain and OperationsAgentService.
  # Actions: book, cancel, reschedule, update, restore, check, query, lookup.
  TOOL_SCHEMA = {
    name: "manage_booking",
    description: "All booking operations: create, cancel, reschedule, update details, restore, check schedule, or look up bookings.\n" \
                 "Actions:\n" \
                 "  book       — check availability and reserve. Requires: customer, date (YYYY-MM-DD), start (HH:MM). Optional: end_time, resource, contact, notes.\n" \
                 "  cancel     — cancel a booking. Requires: date, start. Optional: customer (to narrow match).\n" \
                 "  reschedule — move a booking to a new time. Requires: customer, new_date, new_start. Optional: date, start (to identify original).\n" \
                 "  update     — edit booking details (name, contact, notes, resource) and/or reschedule. Requires: customer. Optional: new_customer, contact, notes, resource, new_date, new_start. Use date+start to identify which booking if ambiguous.\n" \
                 "  restore    — restore a cancelled booking. Requires: customer. Optional: date, start to narrow.\n" \
                 "  check      — check schedule for a date without booking. Requires: date.\n" \
                 "  query      — show schedule for one or more dates. Requires: dates (comma-separated YYYY-MM-DD).\n" \
                 "  lookup     — find bookings. Optional: customer (partial match), status ('confirmed', 'cancelled', or 'all' — default: all for owner, confirmed for customer).",
    parameters: {
      action: { type: "string", required: true, description: "One of: book, cancel, reschedule, update, restore, check, query, lookup" },
      customer: { type: "string", description: "Customer name" },
      date: { type: "string", description: "Date in YYYY-MM-DD format" },
      dates: { type: "string", description: "Comma-separated dates for query action" },
      start: { type: "string", description: "Start time in HH:MM 24h format" },
      end_time: { type: "string", description: "End time in HH:MM 24h format. Omit to use resource default." },
      resource: { type: "string", description: "Resource name. Omit to auto-assign." },
      contact: { type: "string", description: "Customer phone or email explicitly supplied in the conversation. Never infer it from business KB/owner contact details. Omit if unknown." },
      notes: { type: "string", description: "Everything the customer mentioned that isn't their name, contact, date, time, or resource. Always populate this if the customer gave ANY extra details." },
      new_customer: { type: "string", description: "New customer name (for update/rename)." },
      new_date: { type: "string", description: "New date for reschedule/update in YYYY-MM-DD." },
      new_start: { type: "string", description: "New start time for reschedule/update in HH:MM." },
      status: { type: "string", description: "Filter for lookup: 'confirmed', 'cancelled', or 'all'." }
    }
  }.freeze

  def initialize(business)
    @business = business
    @zone = business.time_zone_object
  end

  # ── Query methods ──────────────────────────────────────────────────────

  # Resolves a bookable resource by name (exact → partial → auto-assign first
  # available at the given time). Returns nil if no resources exist.
  def resolve_resource(name, start_time = nil)
    resources = @business.bookable_resources.active
    return nil if resources.empty?

    if name.present?
      found = resources.find_by("lower(name) = ?", name.downcase)
      found ||= resources.where("lower(name) LIKE ?", "%#{ActiveRecord::Base.sanitize_sql_like(name.downcase)}%").first
      return found if found
    end

    # Auto-assign: first resource without a conflicting booking
    return resources.first if start_time.nil?

    tentative_end = start_time + 60.minutes
    resources.order(:id).find do |r|
      !@business.bookings.confirmed
        .where(bookable_resource: r)
        .where("starts_at < ? AND ends_at > ?", tentative_end.utc, start_time.utc)
        .exists?
    end
  end

  # Checks availability for a resource at a given time window.
  # Returns a hash: { conflict: bool, booking: Booking|nil, alternatives: [BookableResource] }
  def check_availability(resource, start_time, end_time, exclude_id: nil)
    scope = Booking.confirmed.where(business: @business)
                   .where("starts_at < ? AND ends_at > ?", end_time.utc, start_time.utc)
    scope = scope.where(bookable_resource: resource) if resource
    scope = scope.where.not(id: exclude_id) if exclude_id

    conflicting = scope.first
    return { conflict: false, booking: nil, alternatives: [] } unless conflicting

    # Find alternative resources that are free at the same time
    exclude_ids = [resource&.id].compact
    alternatives = @business.bookable_resources.active.where.not(id: exclude_ids).select do |r|
      !Booking.confirmed.where(business: @business, bookable_resource: r)
              .where("starts_at < ? AND ends_at > ?", end_time.utc, start_time.utc).exists?
    end

    { conflict: true, booking: conflicting, alternatives: alternatives }
  end

  # Finds a confirmed booking by customer name (fuzzy) and approximate time (±30 min).
  def find_booking(customer_name, start_time)
    @business.bookings.confirmed
             .where("lower(customer_name) LIKE ?", "%#{customer_name.downcase}%")
             .where("starts_at BETWEEN ? AND ?", start_time.utc - 30.minutes, start_time.utc + 30.minutes)
             .first
  end

  # Finds a customer's upcoming bookings. Supports status filtering.
  def find_customer_bookings(customer_name = nil, status: nil, future_only: true, limit: 10)
    scope = @business.bookings
    scope = scope.where("starts_at >= ?", Time.current) if future_only
    scope = scope.where("lower(customer_name) LIKE ?", "%#{customer_name.downcase}%") if customer_name.present?

    case status
    when "confirmed" then scope = scope.confirmed
    when "cancelled" then scope = scope.cancelled
    # "all" or nil — no filter
    end

    scope.order(:starts_at).limit(limit)
  end

  # Parses date + time strings into [start_time_utc, end_time_utc].
  # Uses resource default duration if end_str is blank.
  # Returns [nil, nil] on parse failure.
  def parse_times(date_str, start_str, end_str: nil, resource: nil)
    return [nil, nil] if date_str.blank? || start_str.blank?

    date = Date.parse(date_str)
    # Guard against AI hallucinating the wrong year. If the date is more than
    # 1 year in the future, assume current year was intended. Businesses rarely
    # book more than a year out.
    today = Time.current.in_time_zone(@zone).to_date
    date = Date.new(today.year, date.month, date.day) if date.year > today.year + 1

    start_time = @zone.parse("#{date} #{start_str}:00")

    end_time = if end_str.present?
                 @zone.parse("#{date} #{end_str}:00")
               else
                 duration = resource&.duration_minutes || 60
                 start_time + duration.minutes
               end

    [start_time.utc, end_time.utc]
  rescue ArgumentError
    [nil, nil]
  end

  # Returns schedule string for given dates. Delegates to BookingIntentParser.
  def schedule_for_dates(dates)
    BookingIntentParser.schedule_for_dates(@business, dates)
  end

  # Formats a booking as a human-readable string in the business timezone.
  def format_booking(booking)
    start_local = booking.starts_at.in_time_zone(@zone)
    resource_name = booking.bookable_resource&.name || "Unassigned"
    contact_part = booking.customer_contact.present? ? " (#{booking.customer_contact})" : ""
    notes_part = booking.notes.present? ? " — #{booking.notes}" : ""
    status_part = booking.cancelled? ? " [CANCELLED]" : ""
    "#{booking.customer_name}#{contact_part}: #{resource_name}, " \
    "#{start_local.strftime('%A %b %-d')} #{start_local.strftime('%-I:%M %p')}#{notes_part}#{status_part}"
  end

  # ── Mutation methods ───────────────────────────────────────────────────

  # Creates a confirmed booking. Raises ConflictError if the slot is taken.
  def create!(customer_name:, start_time:, end_time:, resource: nil,
              contact: nil, notes: nil, conversation: nil, booked_by: "ai")
    result = check_availability(resource, start_time, end_time)
    if result[:conflict]
      raise ConflictError.new(
        "Time slot conflict with #{result[:booking].customer_name}",
        conflicting_booking: result[:booking],
        alternatives: result[:alternatives]
      )
    end

    Booking.create!(
      business: @business,
      bookable_resource: resource,
      customer_name: customer_name,
      customer_contact: contact,
      starts_at: start_time,
      ends_at: end_time,
      status: :confirmed,
      notes: notes,
      conversation: conversation,
      booked_by: booked_by
    )
  end

  # Cancels a booking. Returns the cancelled booking, or nil if not found.
  def cancel!(booking)
    return nil unless booking

    booking.update!(status: :cancelled)
    booking
  end

  # Updates a booking's fields and/or reschedules it. Raises ConflictError
  # if the new time slot is taken. Returns the updated booking.
  def update!(booking, changes)
    # If rescheduling, check availability at the new time first
    if changes[:starts_at] && changes[:ends_at]
      result = check_availability(
        changes[:bookable_resource] || booking.bookable_resource,
        changes[:starts_at], changes[:ends_at],
        exclude_id: booking.id
      )
      if result[:conflict]
        raise ConflictError.new(
          "New time slot has a conflict with #{result[:booking].customer_name}",
          conflicting_booking: result[:booking],
          alternatives: result[:alternatives]
        )
      end
    end

    booking.update!(changes)
    booking
  end

  # Restores a cancelled booking. Raises ConflictError if the slot is now taken.
  def restore!(booking)
    result = check_availability(booking.bookable_resource, booking.starts_at, booking.ends_at)
    if result[:conflict]
      raise ConflictError.new(
        "Cannot restore — time slot now has a conflict",
        conflicting_booking: result[:booking],
        alternatives: result[:alternatives]
      )
    end

    booking.update!(status: :confirmed)
    booking
  end
end
