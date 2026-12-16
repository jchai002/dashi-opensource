# Shared helpers for acting on owner approval/rejection across webhook controllers,
# the dashboard MessagesController, and background jobs (ExpireMessageJob).
# Centralizes batch resolution, next-draft notification, locale lookup,
# intent classification, and KB suggestion reply handling.
module MessageActions
  extend ActiveSupport::Concern

  private

  # Resolves an owner reply to a draft notification. Checks for explicit
  # "1"/"2" first, then uses the intent classifier for ambiguous replies.
  # Returns :approve, :reject, :revise, :retry, or :dismiss so the controller
  # can send channel-specific feedback (SMS XML, Telegram message, etc.).
  def resolve_owner_reply(body, message)
    # Failed messages get retry/dismiss flow instead of approve/reject
    if message.send_failed?
      return resolve_failed_reply(body, message)
    end

    case body
    when "1"
      approve_message(message)
    when "2"
      reject_message(message)
    else
      intent = OwnerIntentClassifier.new.classify(body, message)
      case intent
      when :approve then approve_message(message)
      when :reject  then reject_message(message)
      else               revise_message(message, body)
      end
    end
  end

  # Handles owner reply to a send failure notification.
  # "1"/approve intent → retry sending, "2"/reject intent → dismiss.
  def resolve_failed_reply(body, message)
    case body
    when "1"
      retry_send(message)
    when "2"
      dismiss_failed(message)
    else
      intent = OwnerIntentClassifier.new.classify(body, message)
      case intent
      when :approve then retry_send(message)
      else               dismiss_failed(message)
      end
    end
  end

  def approve_message(message)
    message.update!(status: :approved, owner_response: message.ai_draft,
                    approved_at: Time.current, draft_edited: false)
    resolve_batch_siblings(message, :approved)
    PostResponseJob.perform_later(message.id)
    notify_next_pending(message.business)
    :approve
  end

  def reject_message(message)
    message.update!(status: :rejected)
    resolve_batch_siblings(message, :rejected)
    notify_next_pending(message.business)
    :reject
  end

  def retry_send(message)
    if message.outbound_delivery&.unknown?
      NotifySendFailureJob.perform_later(message.id)
      return :delivery_unknown
    end

    message.update!(status: :approved, notified_at: nil)
    PostResponseJob.perform_later(message.id)
    :retry
  end

  def dismiss_failed(message)
    message.update!(status: :rejected)
    notify_next_pending(message.business)
    :dismiss
  end

  def revise_message(message, feedback)
    message.update!(status: :revising, owner_response: feedback, owner_raw_input: feedback)
    ReviseDraftJob.perform_later(message.id)
    :revise
  end

  # Resolve older inbound messages that were batched into this draft.
  def resolve_batch_siblings(message, status = nil)
    resolved_status = status || :expired
    message.batch_siblings_pending.update_all(status: Message.statuses[resolved_status])
  end

  # After the owner acts on one message, check if there are more queued up.
  # Picks the oldest un-notified pending_approval message and sends it.
  def notify_next_pending(business)
    next_message = Message.next_pending_for(business).first
    SendNotificationJob.perform_later(next_message.id) if next_message
  end

  # Routes an unprompted owner message to the Dashi agent. The agent handles
  # bookings, KB/TN updates, KB suggestions, schedule queries, and general
  # questions — all via multi-turn conversation with tool calling.
  # Returns the AI reply text (caller is responsible for sending it back).
  def handle_dashi_agent(business, body, channel:)
    agent = OperationsAgentService.new
    ai_message = agent.reply(business, body, channel: channel)
    ai_message.content
  rescue => e
    Rails.logger.error "[DashiAgent] Failed: #{e.message}"
    nil
  end

  # Handles 1/2 replies to KB update suggestions (matches draft approval UX).
  # Only matches suggestions created in the last 24h to avoid stale matches.
  # Returns true if a pending suggestion was found and handled, false otherwise.
  # @deprecated Use handle_dashi_agent instead — kept for backward compatibility.
  def handle_kb_suggestion_reply(business, body)
    suggestion = business.kb_suggestions.actionable
      .where("created_at > ?", 24.hours.ago)
      .order(:created_at).first
    return false unless suggestion

    case body.to_s.strip
    when "1"
      suggestion.update!(status: :accepted)
      ApplyKbSuggestionJob.perform_later(suggestion.id)
    when "2"
      suggestion.update!(status: :rejected)
    else
      return false
    end
    true
  end

  # Handles unprompted owner messages that might be booking commands.
  # Uses AI to classify and extract booking details from the owner's message.
  # Returns true if handled as a booking command, false otherwise.
  def handle_owner_booking_command(business, body)
    # Skip if business has no bookable resources (booking not configured)
    return false unless business.bookable_resources.active.exists?

    result = classify_owner_booking(business, body)
    return false if result.nil?

    execute_owner_booking(business, result)
    true
  rescue StandardError => e
    Rails.logger.warn "[MessageActions] Owner booking command failed: #{e.message}"
    false
  end

  # Delegates to the shared BookingIntentParser (runs on fast/cheap model).
  def classify_owner_booking(business, body)
    BookingIntentParser.new.parse(body, business: business)
  end

  # Executes a booking command parsed from the owner's text.
  def execute_owner_booking(business, params)
    zone = business.time_zone_object

    date = params["date"]
    start_str = params["start"]
    return unless date.present? && start_str.present?

    start_time = zone.parse("#{date} #{start_str}:00")
    end_time = if params["end"].present?
                 zone.parse("#{date} #{params['end']}:00")
               else
                 resource = resolve_owner_booking_resource(business, params["resource"])
                 duration = resource&.duration_minutes || 60
                 start_time + duration.minutes
               end

    action = params["action"] || "book"

    if action == "cancel"
      booking = business.bookings.confirmed
                        .where("starts_at BETWEEN ? AND ?", start_time.utc - 30.minutes, start_time.utc + 30.minutes)
      booking = booking.where(customer_name: params["customer"]) if params["customer"].present?
      cancelled = booking.first
      if cancelled
        cancelled.update!(status: :cancelled)
        send_owner_booking_confirmation(business, "Cancelled booking at #{start_str} on #{date}.")
      end
    else
      resource = resolve_owner_booking_resource(business, params["resource"])

      Booking.create!(
        business: business,
        bookable_resource: resource,
        customer_name: params["customer"] || "Walk-in",
        customer_contact: params["contact"],
        starts_at: start_time.utc,
        ends_at: end_time.utc,
        status: :confirmed,
        notes: params["service"],
        booked_by: "owner"
      )

      resource_name = resource&.name || "schedule"
      send_owner_booking_confirmation(business,
        I18n.t("sms.booking_confirmed",
               customer: params["customer"] || "Walk-in",
               resource: resource_name,
               date: date,
               time: start_str,
               locale: business.owner_locale))
    end
  end

  # Resolves a resource name from the owner's booking command.
  def resolve_owner_booking_resource(business, name)
    resources = business.bookable_resources.active
    return nil if resources.empty?

    if name.present?
      found = resources.find_by("lower(name) = ?", name.downcase)
      found ||= resources.where("lower(name) LIKE ?", "%#{name.downcase}%").first
      return found if found
    end

    resources.first if resources.count == 1
  end

  # Sends a confirmation message back to the owner.
  def send_owner_booking_confirmation(business, body)
    case business.notification_channel
    when "sms" then Outbound::SmsAdapter.new.send_raw(business, body)
    when "whatsapp" then Outbound::BaseAdapter.whatsapp_adapter.send_raw(business, body)
    when "telegram" then Outbound::TelegramAdapter.new.send_raw(business, body)
    end
  rescue StandardError => e
    Rails.logger.warn "[MessageActions] Failed to send booking confirmation: #{e.message}"
  end
end
