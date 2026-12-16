# Operations agent — the owner's day-to-day AI assistant. Handles all
# unprompted owner messages from any channel (web UI, SMS, WhatsApp, Telegram).
# Capabilities: book appointments, update KB/TN, accept KB suggestions,
# query schedule, and answer general questions — all via native tool calls.
#
# Uses chat_with_tools to let the AI model decide when to invoke tools.
# Tool definitions are in TOOLS, handlers in handle_tool_call.
class OperationsAgentService
  # ── Tool definitions ─────────────────────────────────────────────────
  # Each tool has a name, description, and parameter schema. The provider
  # maps these to the model's native function calling format (e.g., Gemini
  # function_declarations). Adding a new capability = adding a tool here
  # + a handler method below.

  TOOLS = [
    BookingOperations::TOOL_SCHEMA,
    {
      name: "update_knowledge_base",
      description: "Update the permanent business knowledge base with new or changed information (hours, menu, services, pricing, etc.). Use when the owner mentions a permanent change.",
      parameters: {
        update_description: { type: "string", required: true, description: "What to update — e.g. 'lunch hours changed to 11am-3pm' or 'added breakfast menu'" }
      }
    },
    {
      name: "update_temporary_notes",
      description: "Add a time-bound note. Use for ANY situation that will change — out of stock, fully booked, temporary closure, limited-time offer, limited menu ('only serving X today'), reduced hours, staff absence, special events. If the owner says 'today' or 'only' or 'just' about availability, it's almost always a temporary note. Do NOT calculate dates — put relative expressions in date_expression and the system will resolve them.",
      parameters: {
        situation: { type: "string", required: true, description: "What is happening — e.g. 'closed for renovation', 'king crab out of stock', 'fully booked'" },
        date_expression: { type: "string", required: true, description: "Start date in English — e.g. 'next Tuesday', 'this Saturday', 'tomorrow'. For 'next week', use 'next Monday'. Translate from the user's language if needed." },
        end_date_expression: { type: "string", description: "End date in English. REQUIRED for multi-day events — e.g. 'next week' means date_expression='next Monday' + end_date_expression='next Sunday'. Omit only for single-day events." }
      }
    },
    {
      name: "remove_temporary_note",
      description: "Remove an existing temporary note that is no longer relevant, incorrect, or expired. Use when the owner says to remove/undo a TN or when correcting a wrong entry.",
      parameters: {
        search_text: { type: "string", required: true, description: "Text to match against existing notes — e.g. 'April 1' or 'closed'. Partial match is fine." }
      }
    },
    {
      name: "accept_kb_suggestion",
      description: "Accept a pending knowledge base suggestion. Use when the owner approves a suggested KB update.",
      parameters: {
        suggestion_id: { type: "string", required: true, description: "The ID of the KB suggestion to accept" }
      }
    },
    {
      name: "reject_kb_suggestion",
      description: "Reject a pending knowledge base suggestion.",
      parameters: {
        suggestion_id: { type: "string", required: true, description: "The ID of the KB suggestion to reject" }
      }
    },
    {
      name: "resolve_date",
      description: "Convert a relative date expression to an absolute date. ALWAYS use this instead of calculating dates yourself. Examples: 'next Monday', 'this Friday', 'tomorrow', '3 days from now'. Expression MUST be in English — translate from the user's language first if needed.",
      parameters: {
        expression: { type: "string", required: true, description: "The date expression in English, e.g. 'next Monday', 'tomorrow', 'March 31'" }
      }
    }
  ].freeze

  def initialize(provider: AI::ProviderFactory.default_provider)
    @provider = provider
  end

  # Process an owner message from any channel. Saves messages to assistant_messages,
  # invokes the AI with tools, executes any tool calls, and returns the AI's text reply.
  #
  # @param business [Business] the owner's business
  # @param content [String] the owner's message text
  # @param channel [String] "web", "sms", "whatsapp", or "telegram"
  # @return [AssistantMessage] the AI's reply message record
  def reply(business, content, channel: "web")
    @business = business
    @zone = business.time_zone_object

    # Store the owner's message
    business.assistant_messages.create!(role: "user", content: content, channel: channel)

    # Build conversation history and system prompt
    history = build_message_history(business)
    system = build_system_prompt(business)

    # Determine if this business has bookable resources (enable booking tools)
    active_tools = tools_for_business(business)

    # Call AI with tool support — the provider loop handles tool execution.
    # Wrap the handler to capture tool call traces for the audit log.
    tool_traces = []
    handler = ->(name, args) do
      result = handle_tool_call(business, name, args)
      tool_traces << { tool: name, arguments: args, result: result, at: Time.current.iso8601 }
      result
    end

    response = @provider.chat_with_tools(
      messages: history,
      system: system,
      tools: active_tools,
      tool_handler: handler
    )

    AI::UsageLogger.log(business: business, caller: "operations_agent.reply", response: response)

    ai_text = response.text.presence || "I'm sorry, I didn't understand that. Could you try again?"
    business.assistant_messages.create!(
      role: "assistant", content: ai_text, channel: channel,
      tool_data: tool_traces.presence
    )
  end

  private

  # ── System Prompt ──────────────────────────────────────────────────────

  def build_system_prompt(business)
    zone = business.time_zone_object
    now = Time.current.in_time_zone(zone)

    parts = []
    parts << <<~PROMPT
      You are Dashi, a friendly AI assistant for a business owner. You are their personal assistant
      who helps manage their business via text message or web chat.

      Today is #{now.strftime('%A, %B %d, %Y %H:%M')}. Timezone: #{zone.name}.

      You can:
      1. MANAGE BOOKINGS — create, cancel, restore, query schedule, look up customers
      2. UPDATE KNOWLEDGE BASE — permanent business facts (hours, menu, services, pricing)
      3. UPDATE TEMPORARY NOTES — time-bound situations (closed today, out of stock, limited menu, "only serving X today/this week", reduced hours, staff absence, etc.)
      4. HANDLE KB SUGGESTIONS — accept or reject proposed KB updates
      5. ANSWER QUESTIONS — about their schedule, business, etc.

      Guidelines:
      - Keep responses SHORT — 1-2 sentences. This is text messaging.
      - If the owner's intent is ambiguous, ask for clarification BEFORE acting.
        Example: if "tom" could be a customer name or a resource/staff member, ask which one.
      - LANGUAGE: #{language_instruction(business)}
      - Use tools to take actions. Do NOT just say you'll do something — actually call the tool.
      - When a booking is created, confirm with: customer, resource, date, time.
      - Convert relative dates (tomorrow, next Monday) to absolute dates using today's date.
      - TN vs KB: if the owner mentions "today", "this week", "only", "just", "until", or any time-bound qualifier, use update_temporary_notes. Use update_knowledge_base only for permanent changes with no time qualifier.
    PROMPT

    if business.knowledge_base.present?
      parts << "## Current Knowledge Base\n#{business.knowledge_base}"
    end

    if business.temporary_notes.present?
      parts << "## Current Temporary Notes\n#{business.temporary_notes}"
    end

    # Include bookable resources and today's schedule
    resources = business.bookable_resources.active
    if resources.any?
      resource_list = resources.map do |r|
        info = [r.name]
        info << r.service_type if r.service_type.present?
        info << "#{r.duration_minutes} min" if r.duration_minutes.present?
        info.join(", ")
      end
      parts << "## Bookable Resources\n#{resource_list.join("\n")}"

      # Include today's and tomorrow's schedule for context
      today = Time.current.in_time_zone(zone).to_date
      schedule = BookingIntentParser.schedule_for_dates(business, [today, today + 1])
      parts << schedule if schedule.present?
    end

    # Include pending KB suggestions so the agent knows about them
    suggestions = business.kb_suggestions.actionable.where("created_at > ?", 24.hours.ago)
    if suggestions.any?
      parts << "## Pending KB Suggestions"
      suggestions.each do |s|
        parts << "- ID #{s.id}: #{s.suggestion_type} — \"#{s.suggested_update}\""
      end
      parts << "The owner can accept or reject these. If they say '1', 'yes', or 'accept', use accept_kb_suggestion."
    end

    parts.join("\n\n")
  end

  # ── Message History ────────────────────────────────────────────────────

  def build_message_history(business)
    business.assistant_messages.chronological.map do |msg|
      { role: msg.role, content: msg.content }
    end
  end

  # ── Tool Selection ─────────────────────────────────────────────────────

  # Returns the tools available for this business. Booking tools only
  # included if the business has active bookable resources.
  def tools_for_business(business)
    booking_tools = %w[manage_booking]
    suggestion_tools = %w[accept_kb_suggestion reject_kb_suggestion]

    has_resources = business.bookable_resources.active.exists?
    has_suggestions = business.kb_suggestions.actionable.where("created_at > ?", 24.hours.ago).exists?

    TOOLS.select do |tool|
      if booking_tools.include?(tool[:name])
        has_resources
      elsif suggestion_tools.include?(tool[:name])
        has_suggestions
      else
        true
      end
    end
  end

  # ── Tool Handlers ──────────────────────────────────────────────────────

  # Dispatches a tool call to the appropriate handler. Returns a result
  # string that gets appended to the conversation for the AI to see.
  def handle_tool_call(business, tool_name, arguments)
    case tool_name
    when "manage_booking"        then handle_manage_booking(business, arguments)
    when "update_knowledge_base" then handle_update_kb(business, arguments)
    when "update_temporary_notes" then handle_update_tn(business, arguments)
    when "remove_temporary_note" then handle_remove_tn(business, arguments)
    when "accept_kb_suggestion" then handle_accept_suggestion(business, arguments)
    when "reject_kb_suggestion" then handle_reject_suggestion(business, arguments)
    when "resolve_date"         then handle_resolve_date(business, arguments)
    else "Unknown tool: #{tool_name}"
    end
  rescue => e
    Rails.error.report(e, handled: true, severity: :error, source: "owner.tool")
    "Error: #{e.message}"
  end

  # Unified dispatcher for all booking CRUD operations.
  def handle_manage_booking(business, args)
    case args["action"]
    when "book"       then booking_create(business, args)
    when "cancel"     then booking_cancel(business, args)
    when "update"     then booking_update(business, args)
    when "restore"    then booking_restore(business, args)
    when "query"   then booking_query(business, args)
    when "lookup"  then booking_lookup(business, args)
    else "Unknown booking action: #{args['action']}. Use: book, cancel, restore, query, or lookup."
    end
  end

  def booking_create(business, args)
    zone = business.time_zone_object
    now = Time.current.in_time_zone(zone)
    return "Missing required fields: date and start time" unless args["date"].present? && args["start"].present?

    date = resolve_date_expression(args["date"], now)
    return "Could not understand date: '#{args['date']}'" unless date

    ops = booking_ops(business)
    resource = ops.resolve_resource(args["resource"], zone.parse("#{date} #{args['start']}:00"))
    start_time, end_time = ops.parse_times(date.to_s, args["start"], end_str: args["end_time"], resource: resource)

    booking = ops.create!(
      customer_name: args["customer"] || "Walk-in",
      start_time: start_time, end_time: end_time,
      resource: resource, contact: args["contact"],
      notes: args["notes"], booked_by: "owner"
    )

    "Booking created: #{ops.format_booking(booking)}"
  rescue BookingOperations::ConflictError => e
    alts = e.alternatives.map(&:name).join(", ")
    msg = "Time slot conflict: #{e.conflicting_booking.customer_name} already booked that slot."
    msg += " Available alternatives: #{alts}." if alts.present?
    msg
  end

  def booking_cancel(business, args)
    ops = booking_ops(business)
    start_time, = ops.parse_times(args["date"], args["start"])
    return "Missing required fields: date and start time" unless start_time

    booking = ops.find_booking(args["customer"] || "", start_time)
    return "No matching booking found at #{args['start']} on #{args['date']}" unless booking

    ops.cancel!(booking)
    "Cancelled booking for #{booking.customer_name} at #{args['start']} on #{args['date']}"
  end

  # Unified update — handles field changes (name, contact, notes, resource)
  # and/or time changes (new_date, new_start) in a single call.
  def booking_update(business, args)
    return "Customer name required to find the booking" if args["customer"].blank?

    ops = booking_ops(business)
    zone = business.time_zone_object
    now = Time.current.in_time_zone(zone)

    # Find the booking to update
    bookings = ops.find_customer_bookings(args["customer"], status: "confirmed")
    if args["date"].present? && args["start"].present?
      start_time, = ops.parse_times(args["date"], args["start"])
      bookings = bookings.where("starts_at BETWEEN ? AND ?", start_time - 30.minutes, start_time + 30.minutes) if start_time
    end
    booking = bookings.first
    return "No upcoming booking found for '#{args['customer']}'" unless booking

    changes = {}
    updated_descriptions = []

    # Field changes
    if args["new_customer"].present?
      changes[:customer_name] = args["new_customer"]
      updated_descriptions << "name → #{args['new_customer']}"
    end
    if args.key?("contact")
      changes[:customer_contact] = args["contact"]
      updated_descriptions << "contact"
    end
    if args.key?("notes")
      changes[:notes] = args["notes"]
      updated_descriptions << "notes"
    end
    if args["resource"].present?
      new_resource = ops.resolve_resource(args["resource"], booking.starts_at)
      if new_resource && new_resource != booking.bookable_resource
        changes[:bookable_resource] = new_resource
        updated_descriptions << "resource → #{new_resource.name}"
      end
    end

    # Time changes (reschedule)
    if args["new_date"].present? && args["new_start"].present?
      new_date = resolve_date_expression(args["new_date"], now)
      return "Could not understand new date: '#{args['new_date']}'" unless new_date

      new_start = zone.parse("#{new_date} #{args['new_start']}:00")
      duration = booking.ends_at - booking.starts_at
      new_end = new_start + duration

      changes[:starts_at] = new_start.utc
      changes[:ends_at] = new_end.utc
      updated_descriptions << "moved to #{new_date.strftime('%A %b %-d')} #{new_start.strftime('%-I:%M %p')}"
    end

    return "No changes to apply" if changes.empty?

    ops.update!(booking, changes)
    "Updated #{booking.reload.customer_name}'s booking: #{updated_descriptions.join(', ')}"
  rescue BookingOperations::ConflictError
    "Cannot reschedule — new time slot has a conflict."
  end

  def booking_restore(business, args)
    return "Customer name required to restore a booking" if args["customer"].blank?

    ops = booking_ops(business)
    scope = business.bookings.cancelled
                     .where("lower(customer_name) LIKE ?", "%#{args['customer'].downcase}%")

    if args["date"].present? && args["start"].present?
      start_time, = ops.parse_times(args["date"], args["start"])
      scope = scope.where("starts_at BETWEEN ? AND ?", start_time - 30.minutes, start_time + 30.minutes) if start_time
    end

    booking = scope.order(updated_at: :desc).first
    return "No cancelled booking found for '#{args['customer']}'" unless booking

    ops.restore!(booking)
    "Restored booking: #{ops.format_booking(booking)}"
  rescue BookingOperations::ConflictError
    "Cannot restore — time slot now has a conflict. Rebook instead."
  end

  def booking_query(business, args)
    raw = args["dates"].presence || args["date"].presence
    return "No dates provided" if raw.blank?

    dates = raw.split(",").map { |d| Date.parse(d.strip) }
    booking_ops(business).schedule_for_dates(dates)
  rescue Date::Error => e
    "Invalid date: #{e.message}"
  end

  def booking_lookup(business, args)
    ops = booking_ops(business)
    bookings = ops.find_customer_bookings(
      args["customer"].presence,
      status: args["status"]
    )

    name = args["customer"].to_s.strip
    return "No upcoming bookings found#{" for '#{name}'" if name.present?}" if bookings.empty?

    lines = bookings.map { |b| ops.format_booking(b) }
    "Found #{bookings.size} booking(s):\n#{lines.join("\n")}"
  end

  def handle_update_kb(business, args)
    # Trigger a full KB re-extraction from the conversation, which will
    # pick up the new information the owner just provided.
    ExtractKnowledgeJob.perform_later(business.id)
    "Knowledge base update queued. The change will be reflected shortly."
  end

  def handle_update_tn(business, args)
    situation = args["situation"]
    return "No situation provided" if situation.blank?

    zone = business.time_zone_object
    now = Time.current.in_time_zone(zone)

    # Resolve dates server-side — never trust AI date math
    start_date = resolve_date_expression(args["date_expression"], now)
    end_date = resolve_date_expression(args["end_date_expression"], now) if args["end_date_expression"].present?

    return "Could not understand date: '#{args['date_expression']}'" unless start_date

    # Build the note with Ruby-computed dates
    date_str = if end_date
                 "#{start_date.strftime('%B %-d, %Y')} – #{end_date.strftime('%B %-d, %Y')}"
               else
                 start_date.strftime("%B %-d, %Y")
               end
    note = "#{situation.strip.capitalize} — #{date_str}"

    existing = strip_expired_notes(business)
    updated = existing.blank? ? "- #{note}" : "#{existing}\n- #{note}"
    business.update!(temporary_notes: updated)
    "Added to temporary notes: #{note}"
  end

  def handle_remove_tn(business, args)
    search = args["search_text"].to_s.strip.downcase
    return "No search text provided" if search.blank?

    existing = strip_expired_notes(business)
    lines = existing.lines
    matching = lines.select { |l| l.downcase.include?(search) }

    return "No matching note found for '#{args['search_text']}'" if matching.empty?

    remaining = lines.reject { |l| l.downcase.include?(search) }
    business.update!(temporary_notes: remaining.join.strip.presence)
    "Removed #{matching.size} note(s) matching '#{args['search_text']}'"
  end

  def handle_accept_suggestion(business, args)
    suggestion = business.kb_suggestions.find_by(id: args["suggestion_id"])
    return "Suggestion not found" unless suggestion

    suggestion.update!(status: :accepted)
    ApplyKbSuggestionJob.perform_later(suggestion.id)
    "KB suggestion accepted and will be applied shortly."
  end

  def handle_reject_suggestion(business, args)
    suggestion = business.kb_suggestions.find_by(id: args["suggestion_id"])
    return "Suggestion not found" unless suggestion

    suggestion.update!(status: :rejected)
    "KB suggestion rejected."
  end

  # Resolves a relative date expression to an absolute date using Chronic.
  # Falls back to Date.parse for absolute dates. Returns a human-readable
  # string with the correct day-of-week computed by Ruby, not the AI.
  def handle_resolve_date(business, args)
    expr = args["expression"].to_s.strip
    return "No date expression provided" if expr.blank?

    zone = business.time_zone_object
    now = Time.current.in_time_zone(zone)

    # Try Chronic first for natural language, fall back to Date.parse
    parsed = if defined?(Chronic)
               Chronic.parse(expr, now: now)
             end
    parsed ||= zone.parse(expr) rescue nil
    parsed ||= Date.parse(expr) rescue nil

    return "Could not understand date: '#{expr}'" unless parsed

    date = parsed.to_date
    "#{date.strftime('%A, %B %-d, %Y')} (#{date.strftime('%Y-%m-%d')})"
  end

  # ── Language ──────────────────────────────────────────────────────────

  # If the business has a preferred language set (and it's not English),
  # always reply in that language. Otherwise, mirror the owner's language.
  def language_instruction(business)
    lang = business.preferred_language
    if lang.present? && lang != "en"
      "Always reply in #{I18n.t("languages.#{lang}", default: lang)}. The owner's preferred language is #{lang}."
    else
      "Reply in whatever language the owner uses. If they write in Chinese, reply in Chinese. If English, reply in English."
    end
  end

  # ── Helpers ────────────────────────────────────────────────────────────

  # Resolves a date expression string to a Date object using Chronic.
  # Returns nil if unparseable. Used by tool handlers to avoid AI date math.
  def resolve_date_expression(expr, now)
    return nil if expr.blank?

    parsed = Chronic.parse(expr, now: now)
    parsed ||= Date.parse(expr) rescue nil
    parsed&.to_date
  end

  # Strips expired notes from TN. A note is expired if it contains a date
  # that has already passed. Notes without recognizable dates are kept.
  # Returns the cleaned string (does NOT persist — caller decides).
  def strip_expired_notes(business)
    existing = business.temporary_notes.to_s.strip
    return "" if existing.blank?

    today = Date.current

    kept = existing.lines.select do |line|
      # Try to find a date in the line. Keep the note if:
      # - no date found (can't determine expiry, keep it safe)
      # - date is today or in the future
      dates = line.scan(/[A-Z][a-z]+ \d{1,2},? \d{4}/).filter_map { |d| Date.parse(d) rescue nil }
      dates.empty? || dates.any? { |d| d >= today }
    end

    kept.join.strip
  end

  # Memoized BookingOperations instance for the current business.
  def booking_ops(business)
    @booking_ops ||= BookingOperations.new(business)
  end
end
