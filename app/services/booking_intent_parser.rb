# Lightweight AI pre-pass that extracts booking intent from a message.
# Used by both the customer-facing Brain (DM flow) and the owner booking
# command flow (SMS/WhatsApp/Telegram). Runs on a cheap/fast model
# (Gemini Flash Lite) since it's pure structured extraction, no reasoning.
#
# Returns a hash like:
#   { "action" => "book", "date" => "2026-03-31", "start" => "19:00",
#     "resource" => "Table 1", "customer" => "Tony", "party_size" => "4" }
# Returns nil if the message has no booking intent.
class BookingIntentParser
  def initialize(provider: self.class.fast_provider)
    @provider = provider
  end

  def self.fast_provider
    AI::ProviderFactory.fast_provider
  end

  # Extracts booking intent from a message. Returns parsed hash or nil.
  def parse(message_text, business:)
    Telemetry::Tracing.in_span("booking.intent", attributes: { "dashi.outcome" => "no_intent" }, record_exception: false) do |span|
      intent = extract_intent(message_text, business: business)
      if intent
        span.set_attribute("dashi.outcome", "detected")
        span.set_attribute("dashi.booking.intent_fields", intent.keys.map(&:to_s).sort)
      end
      intent
    end
  end

  private def extract_intent(message_text, business:)
    return nil unless business.bookable_resources.active.exists?

    zone = business.time_zone_object
    tz_name = zone.name
    now = Time.current.in_time_zone(zone)
    resource_names = business.bookable_resources.active.pluck(:name).join(", ")

    system_prompt = <<~PROMPT
      You extract booking intent from messages. The sender may write in any language.
      Today is #{now.strftime('%A, %B %d, %Y %H:%M')}. Timezone: #{tz_name}.
      Available resources: #{resource_names}

      If this message contains a booking request (book, reserve, cancel, block), return JSON:
      {"action": "book"|"cancel"|"block", "resource": "...", "date": "YYYY-MM-DD",
       "start": "HH:MM", "end": "HH:MM", "customer": "...", "contact": "...",
       "party_size": "...", "notes": "..."}
      Omit fields you can't determine. Resolve relative dates to absolute YYYY-MM-DD.

      If this is NOT a booking request, return exactly: NONE
      Return ONLY the JSON or NONE, nothing else.
    PROMPT

    response = @provider.draft(
      prompt: message_text,
      system: system_prompt,
      max_tokens: 300
    )

    text = response.text.to_s.strip
    return nil if text == "NONE" || text.start_with?("NONE")

    text = text.sub(/\A```(?:json)?\s*/, "").sub(/\s*```\z/, "")
    parsed = JSON.parse(text)
    parsed.is_a?(Hash) ? parsed : nil
  rescue JSON::ParserError
    Telemetry::Tracing.degraded("booking.intent.invalid_json")
    nil
  end

  # Queries the booking schedule for specific dates extracted by parse().
  # Returns a formatted string to inject into the Brain prompt.
  def self.schedule_for_dates(business, dates)
    return "" if dates.empty?

    resources = business.bookable_resources.active
    return "" if resources.empty?

    zone = business.time_zone_object

    lines = ["\n## Booking Schedule"]

    dates.each do |date|
      date = Date.parse(date) if date.is_a?(String)
      lines << date.strftime("%A, %b %d, %Y")

      bookings = business.bookings.confirmed
                         .for_date(date, zone.name)
                         .includes(:bookable_resource)
                         .order(:starts_at)

      if bookings.empty?
        lines << "  (no bookings — all resources available)"
      else
        grouped = bookings.group_by { |b| b.bookable_resource&.name || "Unassigned" }
        resources.each do |resource|
          resource_bookings = grouped[resource.name] || []
          if resource_bookings.any?
            slots = resource_bookings.map do |b|
              start_local = b.starts_at.in_time_zone(zone).strftime("%-H:%M")
              end_local = b.ends_at.in_time_zone(zone).strftime("%-H:%M")
              name_part = b.customer_name.present? ? " #{b.customer_name}" : ""
              "#{start_local}-#{end_local}#{name_part}"
            end
            lines << "  #{resource.name}: #{slots.join(', ')}"
          else
            lines << "  #{resource.name}: (available)"
          end
        end
      end
    end

    resource_list = resources.map do |r|
      parts = [r.name]
      parts << r.service_type if r.service_type.present?
      parts << "#{r.duration_minutes} min default" if r.duration_minutes.present?
      parts.join(", ")
    end
    lines << "\nAvailable resources: #{resource_list.join('; ')}"

    lines.join("\n")
  end
end
