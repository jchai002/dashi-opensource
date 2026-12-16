# Merges Google Business Profile location data into a business's knowledge base.
# Called after a Google OAuth connection is established. Formats the raw GBP
# location hash into markdown and either sets it as the initial KB (if blank)
# or uses AI to merge new data without overwriting existing owner content.
class GoogleKnowledgeBaseMerger
  def initialize(business, google_location_data)
    @business = business
    @location_data = google_location_data
  end

  def call
    google_kb = format_google_data
    return if google_kb.blank?

    if @business.knowledge_base.blank?
      @business.update!(knowledge_base: google_kb)
      Rails.logger.info "[GoogleKnowledgeBaseMerger] Auto-populated knowledge base for business #{@business.id}"
    else
      merge_into_existing_kb(google_kb)
    end
  end

  private

  # Formats GBP location data into markdown text suitable for the knowledge base.
  def format_google_data
    lines = []

    title = @location_data["title"]
    lines << "# #{title}" if title.present?

    description = @location_data.dig("profile", "description")
    lines << "\n#{description}" if description.present?

    category = @location_data.dig("categories", "primaryCategory", "displayName")
    lines << "\n**Category:** #{category}" if category.present?

    append_address(lines)
    append_phone(lines)
    append_website(lines)
    append_hours(lines)

    lines.join("\n").presence
  end

  def append_address(lines)
    address_parts = []
    address_lines = @location_data.dig("storefrontAddress", "addressLines")
    address_parts << address_lines.join(", ") if address_lines.present?
    city = @location_data.dig("storefrontAddress", "locality")
    state = @location_data.dig("storefrontAddress", "administrativeArea")
    postal = @location_data.dig("storefrontAddress", "postalCode")
    city_line = [city, state].compact_blank.join(", ")
    city_line += " #{postal}" if postal.present?
    address_parts << city_line if city_line.present?
    if address_parts.any?
      lines << "\n## Location"
      lines << address_parts.join("\n")
    end
  end

  def append_phone(lines)
    phone = @location_data.dig("phoneNumbers", "primaryPhone")
    lines << "\n**Phone:** #{phone}" if phone.present?
  end

  def append_website(lines)
    website = @location_data["websiteUri"]
    lines << "\n**Website:** #{website}" if website.present?
  end

  def append_hours(lines)
    periods = @location_data.dig("regularHours", "periods")
    return unless periods.present?

    lines << "\n## Hours"
    day_names = %w[SUNDAY MONDAY TUESDAY WEDNESDAY THURSDAY FRIDAY SATURDAY]
    periods_by_day = periods.group_by { |p| p["openDay"] }
    day_names.each do |day|
      day_periods = periods_by_day[day]
      next unless day_periods

      hours_str = day_periods.map do |p|
        open_time = format_time(p["openTime"])
        close_time = format_time(p["closeTime"])
        "#{open_time} - #{close_time}"
      end.join(", ")
      lines << "- #{day.capitalize}: #{hours_str}"
    end
  end

  # Formats a GBP time hash {"hours"=>9, "minutes"=>0} into "9:00 AM"
  def format_time(time_hash)
    return "?" unless time_hash
    h = time_hash["hours"] || 0
    m = time_hash["minutes"] || 0
    period = h >= 12 ? "PM" : "AM"
    display_h = h == 0 ? 12 : (h > 12 ? h - 12 : h)
    format("%d:%02d %s", display_h, m, period)
  end

  # Uses AI to merge Google data into an existing KB without overwriting.
  # Adds new info (e.g. hours, phone) but keeps existing content intact.
  def merge_into_existing_kb(google_data)
    provider = Brain.default_provider
    prompt = <<~PROMPT
      Here is an existing knowledge base for a business:

      #{@business.knowledge_base}

      ---

      Here is new data from their Google Business Profile:

      #{google_data}

      ---

      Merge the Google data into the existing knowledge base. Rules:
      - Add any NEW information from Google that is missing from the existing KB
        (e.g. if KB has no hours but Google does, add the hours)
      - Do NOT overwrite existing KB content — the owner's own data takes priority
      - Keep the existing KB structure and formatting
      - Output ONLY the merged markdown document, nothing else
    PROMPT

    response = provider.draft(
      prompt: prompt,
      system: "You merge business data without losing existing information.",
      max_tokens: nil
    )

    if response.text.present?
      @business.update!(knowledge_base: response.text)
      Rails.logger.info "[GoogleKnowledgeBaseMerger] Merged Google data into knowledge base for business #{@business.id}"
    end
  rescue => e
    Rails.logger.error "[GoogleKnowledgeBaseMerger] KB merge failed: #{e.message}"
  end
end
