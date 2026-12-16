# Reads the business Knowledge Base, asks AI to extract bookable resources
# (staff, tables, rooms, stations), and syncs them to the bookable_resources
# table. New names get created, removed names get voided (active: false).
# Voided resources with future bookings trigger an owner notification.
#
# Triggered after KB edits (BusinessesController#update, ApplyKbSuggestionJob).
# Skips entirely if the AI returns unparseable JSON — never corrupt on bad data.
class SyncBookableResourcesJob < ApplicationJob
  queue_as :default

  # Only one sync per business at a time — prevents race conditions.
  limits_concurrency to: 1, key: ->(business_id) {
    "sync_resources:#{business_id}"
  }

  def perform(business_id)
    business = Business.find(business_id)
    kb = business.knowledge_base.to_s
    return if kb.blank?

    extracted = extract_resources(kb)
    return if extracted.nil? # AI returned bad JSON — bail

    existing = business.bookable_resources.index_by { |r| r.name.downcase }
    extracted_names = extracted.map { |r| r["name"]&.downcase }.compact.to_set

    # Create new or reactivate existing resources
    extracted.each do |resource_data|
      name = resource_data["name"]
      next if name.blank?

      record = existing[name.downcase]
      if record
        record.update!(
          service_type: resource_data["service_type"] || record.service_type,
          duration_minutes: resource_data["duration_minutes"] || record.duration_minutes,
          active: true
        )
      else
        business.bookable_resources.create!(
          name: name,
          service_type: resource_data["service_type"],
          duration_minutes: resource_data["duration_minutes"],
          active: true
        )
      end
    end

    # Void resources no longer in KB
    voided_resources = []
    existing.each do |lower_name, record|
      next unless record.active?
      next if extracted_names.include?(lower_name)

      record.update!(active: false)
      voided_resources << record
    end

    # Notify owner about voided resources with future bookings
    voided_resources.each do |resource|
      future_count = resource.future_bookings.count
      next if future_count.zero?

      notify_owner_voided_resource(business, resource, future_count)
    end

    Rails.logger.info "[SyncBookableResources] Synced #{extracted.size} resources for business #{business.id} " \
                      "(#{voided_resources.size} voided)"
  end

  private

  # Calls AI to extract bookable resources from KB text as a JSON array.
  # Returns parsed array on success, nil on failure.
  def extract_resources(kb_text)
    system_prompt = <<~PROMPT
      You extract bookable resources from a business knowledge base.
      Return a JSON array of objects with these fields:
      - "name": the resource name (staff name, table number, room name, station name)
      - "service_type": what type of resource it is (e.g. "nail tech", "4-seat table", "massage room")
      - "duration_minutes": default session duration in minutes (null if not specified)

      Only include clearly bookable entities — staff members, rooms, tables, chairs, stations, lanes.
      Do NOT include services, products, or business info that aren't bookable resources.

      IMPORTANT: When the KB mentions a quantity (e.g., "10 tables", "4 nail stations", "3 massage rooms"),
      expand into individual resources: "Table 1", "Table 2", ... "Table 10".
      For named staff (e.g., "Tammy", "Lisa"), keep the individual names as-is.

      Return `[]` if no bookable resources are found.
      Return ONLY the JSON array, no markdown formatting or explanation.
    PROMPT

    response = Brain.default_provider.draft(
      prompt: kb_text,
      system: system_prompt,
      max_tokens: 2000
    )

    json_text = response.text.strip
    # Strip markdown code fences if present
    json_text = json_text.sub(/\A```(?:json)?\s*/, "").sub(/\s*```\z/, "")

    parsed = JSON.parse(json_text)
    return nil unless parsed.is_a?(Array)

    parsed
  rescue JSON::ParserError => e
    Rails.logger.warn "[SyncBookableResources] AI returned unparseable JSON: #{e.message}"
    nil
  end

  # Sends a notification to the owner about a voided resource with active bookings.
  # Uses the same channel-dispatch pattern as other notification jobs.
  def notify_owner_voided_resource(business, resource, count)
    locale = business.owner_locale
    body = I18n.t("sms.resource_voided",
                  name: resource.name, count: count, locale: locale)

    case business.notification_channel
    when "sms"
      Outbound::SmsAdapter.new.send_raw(business, body)
    when "whatsapp"
      Outbound::BaseAdapter.whatsapp_adapter.send_raw(business, body)
    when "telegram"
      Outbound::TelegramAdapter.new.send_raw(business, body)
    end
  rescue StandardError => e
    Rails.logger.warn "[SyncBookableResources] Failed to notify owner about voided resource: #{e.message}"
  end
end
