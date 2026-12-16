# Provisions restricted Gemini Live credentials; browsers own the streaming
# connection. Interview rules and session ownership belong to onboarding services.
require "net/http"
require "json"

module AI
  module Providers
    class GeminiLiveProvider < Provider
      ENDPOINT = URI("https://generativelanguage.googleapis.com/v1beta/auth_tokens")
      DEFAULT_MODEL = "gemini-3.8-live"

      class ProvisioningError < StandardError; end

      attr_reader :model

      def initialize(model: ENV.fetch("GEMINI_LIVE_MODEL", DEFAULT_MODEL))
        @model = model
      end

      def provision(setup:, expires_at:, new_session_expires_at:)
        key = ENV["GEMINI_API_KEY"]
        raise ProvisioningError, "Gemini Live is not configured" if key.blank?

        request = Net::HTTP::Post.new(ENDPOINT)
        request["x-goog-api-key"] = key
        request["Content-Type"] = "application/json"
        # This is the REST wire schema, not the SDK's liveConnectConstraints.
        # With no fieldMask, Google uses this entire setup and ignores client setup.
        request.body = JSON.generate(
          uses: 1, expireTime: expires_at.iso8601,
          newSessionExpireTime: new_session_expires_at.iso8601,
          bidiGenerateContentSetup: setup
        )
        http = Net::HTTP.new(ENDPOINT.host, ENDPOINT.port)
        http.use_ssl = true
        http.open_timeout = 5
        http.read_timeout = 10
        http.write_timeout = 5
        http.max_retries = 0
        response = http.request(request)
        unless response.is_a?(Net::HTTPSuccess)
          # Never include Google's body: it can echo the submitted prompt/key.
          raise ProvisioningError, "Gemini Live provisioning failed (HTTP #{response.code.to_i})"
        end

        payload = JSON.parse(response.body)
        raise ProvisioningError, "Invalid Gemini Live token response" unless payload.is_a?(Hash)
        token = payload.fetch("name")
        unless token.is_a?(String) && token.match?(/\Aauth_tokens\/\S+\z/) && token.bytesize <= 8192
          raise ProvisioningError, "Invalid Gemini Live token response"
        end
        token
      rescue JSON::ParserError, KeyError, TypeError
        raise ProvisioningError, "Invalid Gemini Live token response", cause: nil
      rescue Timeout::Error, SocketError, SystemCallError, IOError, OpenSSL::SSL::SSLError, Net::HTTPBadResponse
        raise ProvisioningError, "Gemini Live provisioning unavailable", cause: nil
      end
    end
  end
end
