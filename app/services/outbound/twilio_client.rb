# Shared Twilio REST client and phone number lookup.
# Include in jobs or services that need to send SMS directly
# (outside of Outbound::SmsAdapter's full notification flow).
module Outbound
  module TwilioClient
    private

    def twilio_client
      Twilio::REST::Client.new(
        ENV.fetch("TWILIO_ACCOUNT_SID") { Rails.application.credentials.dig(:twilio_account_sid) },
        ENV.fetch("TWILIO_AUTH_TOKEN") { Rails.application.credentials.dig(:twilio_auth_token) }
      )
    end

    def twilio_phone_number
      ENV.fetch("TWILIO_PHONE_NUMBER") { Rails.application.credentials.dig(:twilio_phone_number) }
    end
  end
end
