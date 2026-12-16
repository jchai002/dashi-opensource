# Prepares every approved customer reply; booking changes and their delivery record commit together.
class ApprovedReply
  def prepare!(message, notify_owner: true)
    message.business.with_lock do
      message.lock!
      existing = message.outbound_delivery
      next existing if existing
      next unless message.approved?

      Outbound::ReplyAdapter.adapter_class(message) # Reject unsupported destinations before scheduling a send.
      booking_ids = message.booking_params.present? ? ApprovedBooking.new.apply!(message) : []
      OutboundDelivery.create!(message: message, version: message.reply_version,
        body: message.owner_response.presence || message.ai_draft, booking_ids: booking_ids,
        notify_owner: notify_owner, next_attempt_at: Time.current)
    end
  end
end
