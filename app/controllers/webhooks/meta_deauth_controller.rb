# Handles the Meta Deauthorize Callback. When a user removes Dashi from
# their Facebook account settings, Meta sends a signed_request POST to
# this endpoint. We decode it, find the matching PlatformConnections by
# the Facebook user ID stored in credentials, and revoke them.
#
# Configure this URL in Meta App Dashboard → Settings → Basic →
# "Deauthorize Callback URL": https://app.example.com/webhooks/meta/deauth
module Webhooks
  class MetaDeauthController < ApplicationController
    skip_before_action :verify_authenticity_token

    # POST /webhooks/meta/deauth
    def create
      signed_request = params["signed_request"]
      data = decode_signed_request(signed_request)

      unless data
        Rails.logger.warn "[Meta Deauth] Invalid or missing signed_request"
        head :bad_request
        return
      end

      user_id = data["user_id"]&.to_s
      unless user_id.present?
        Rails.logger.warn "[Meta Deauth] No user_id in payload"
        head :bad_request
        return
      end

      revoked = revoke_connections_for_user(user_id)
      Rails.logger.info "[Meta Deauth] Revoked #{revoked} connection(s) for fb_user_id=#{user_id}"

      # Meta expects a JSON response with a confirmation code
      render json: { confirmation_code: user_id }, status: :ok
    end

    private

    # Decodes a Meta signed_request: base64url(sig).base64url(payload),
    # verified with HMAC-SHA256 using the app secret.
    def decode_signed_request(signed_request)
      return nil if signed_request.blank?

      encoded_sig, encoded_payload = signed_request.split(".", 2)
      return nil unless encoded_sig && encoded_payload

      sig = base64url_decode(encoded_sig)
      payload_json = base64url_decode(encoded_payload)
      return nil unless sig && payload_json

      expected_sig = OpenSSL::HMAC.digest("SHA256", meta_app_secret, encoded_payload)
      return nil unless ActiveSupport::SecurityUtils.secure_compare(sig, expected_sig)

      JSON.parse(payload_json)
    rescue JSON::ParserError, ArgumentError
      nil
    end

    def base64url_decode(str)
      # Pad to multiple of 4, convert URL-safe chars to standard base64
      str = str.tr("-_", "+/")
      pad = (4 - str.length % 4) % 4
      str += "=" * pad
      Base64.strict_decode64(str)
    rescue ArgumentError
      nil
    end

    # Finds all Facebook connections belonging to this user and revokes them
    # (plus their child Instagram connections).
    def revoke_connections_for_user(fb_user_id)
      count = 0
      PlatformConnection.active.where(platform: "facebook").find_each do |conn|
        if conn.credentials["fb_user_id"] == fb_user_id
          conn.revoke!
          count += 1
        end
      end
      count
    end

    def meta_app_secret
      ENV.fetch("META_APP_SECRET") { Rails.application.credentials.dig(:meta_app_secret) }
    end
  end
end
