# Applies only booking domain changes inside the approved reply transaction.
class ApprovedBooking
  class InvalidPlan < StandardError; end

  # Called inside ApprovedReply's transaction. No send or delivery state belongs here.
  def apply!(message)
    unless message.conversation.direct_message? && %w[facebook instagram].include?(message.conversation.platform)
      raise InvalidPlan, "Booking requires a supported DM conversation"
    end
    actions = message.booking_params.is_a?(Array) ? message.booking_params : [message.booking_params]
    raise InvalidPlan, "No booking actions" if actions.empty?

    actions.map { |params| apply_action!(message, params) }
  end

  private

  def apply_action!(message, params)
    raise InvalidPlan, "Invalid booking action" unless params.is_a?(Hash)

    ops = BookingOperations.new(message.business)
    resource = ops.resolve_resource(params["resource"])
    starts_at, ends_at = ops.parse_times(params["date"], params["start"],
      end_str: params["end"] || params["end_time"], resource: resource)
    raise InvalidPlan, "Invalid booking times" unless starts_at && ends_at && ends_at > starts_at

    customer = params["customer"].presence || message.conversation.customer_name
    raise InvalidPlan, "Missing customer" if customer.blank?

    case params["action"]
    when "book"
      contact = params["contact"]
      contact = nil unless BookingContactValidator.new(message).valid?(contact)
      ops.create!(customer_name: customer, start_time: starts_at, end_time: ends_at,
        resource: resource, contact: contact, notes: params["service"] || params["notes"],
        conversation: message.conversation, booked_by: "ai").id
    when "cancel"
      # An ambiguous or missing target must roll back the whole plan, including reschedules.
      matches = message.business.bookings.confirmed.where(customer_name: customer, starts_at: starts_at).limit(2).to_a
      raise InvalidPlan, "Cancellation requires one matching booking" unless matches.one?

      ops.cancel!(matches.first).id
    else
      raise InvalidPlan, "Unsupported booking action"
    end
  end
end
