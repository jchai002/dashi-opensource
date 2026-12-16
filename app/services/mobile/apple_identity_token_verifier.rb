# Verifies native Sign in with Apple identity tokens for the mobile API.
# The mobile app receives the token from iOS and this service validates the
# signature and audience before account creation or login.
require "json"
require "net/http"
require "jwt"

module Mobile
  class AppleIdentityTokenVerifier
    APPLE_ISSUER = "https://appleid.apple.com"
    APPLE_KEYS_URL = URI("https://appleid.apple.com/auth/keys")
    DEFAULT_CLIENT_ID = "com.example.dashi"

    class VerificationError < StandardError; end

    def initialize(identity_token:, client_id: ENV.fetch("APPLE_CLIENT_ID", DEFAULT_CLIENT_ID))
      @identity_token = identity_token.to_s
      @client_id = client_id
    end

    def verify!
      raise VerificationError, "Identity token is missing" if identity_token.blank?

      header = JWT.decode(identity_token, nil, false).last
      key_data = apple_keys.find { |key| key["kid"] == header["kid"] }
      raise VerificationError, "Apple signing key was not found" unless key_data

      public_key = JWT::JWK.import(key_data).public_key
      claims, = JWT.decode(
        identity_token,
        public_key,
        true,
        algorithm: "RS256",
        iss: APPLE_ISSUER,
        verify_iss: true,
        aud: client_id,
        verify_aud: true
      )

      claims
    rescue JWT::DecodeError, JSON::ParserError, Net::HTTPError => e
      raise VerificationError, e.message
    end

    private

    attr_reader :identity_token, :client_id

    def apple_keys
      Rails.cache.fetch("mobile/apple_identity_keys", expires_in: 6.hours) do
        response = Net::HTTP.get_response(APPLE_KEYS_URL)
        raise Net::HTTPError.new("Apple keys request failed", response) unless response.is_a?(Net::HTTPSuccess)

        JSON.parse(response.body).fetch("keys")
      end
    end
  end
end
