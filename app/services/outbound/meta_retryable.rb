# Shared retry and auth-revocation logic for Meta Graph API calls.
# - with_retry: retries transient 500 errors with exponential backoff
# - with_koala_auth_check: rescues Koala auth errors, revokes the connection
# - check_ig_auth_response: checks Faraday responses for Instagram auth errors
module Outbound
  module MetaRetryable
    # Shared delivery contract: an explicit 4xx rejection is distinguishable from an uncertain send.
    def with_koala_delivery(connection)
      with_koala_auth_check(connection) { yield }
    rescue Koala::Facebook::APIError => error
      status = error.http_status.to_i
      raise unless (400..499).cover?(status) && status != 408

      raise DeliveryRejected.new("Meta delivery rejected (#{status})", retryable: status == 429)
    end

    def check_ig_delivery_response(response, connection, context)
      check_ig_auth_response(response, connection, context)
    rescue StandardError
      if (400..499).cover?(response.status) && response.status != 408
        raise DeliveryRejected.new("Instagram delivery rejected (#{response.status})", retryable: response.status == 429)
      end
      raise
    end

    def with_retry(context, max_retries: 2)
      attempts = 0
      begin
        yield
      rescue => e
        attempts += 1
        if attempts <= max_retries && e.message.include?("is_transient")
          Rails.logger.warn "[#{self.class.name}] Transient error on #{context}, retry #{attempts}/#{max_retries}"
          sleep(attempts * 2)
          retry
        end
        raise
      end
    end

    # Wraps a Koala Graph API call. On AuthenticationError, revokes the
    # connection (so webhook processing stops) and re-raises.
    def with_koala_auth_check(connection)
      yield
    rescue Koala::Facebook::AuthenticationError => e
      connection.revoke!
      Rails.logger.error "[#{self.class.name}] Token revoked for connection #{connection.id}: #{e.message}"
      raise
    end

    # Checks a Faraday response from the Instagram Graph API for auth errors.
    # Revokes the connection and raises if the token is invalid (401 or code 190).
    def check_ig_auth_response(response, connection, context)
      body = response.body.is_a?(Hash) ? response.body : (JSON.parse(response.body) rescue {})
      if response.status == 401 || body.dig("error", "code") == 190
        connection.revoke!
        Rails.logger.error "[#{self.class.name}] Token revoked for connection #{connection.id}: #{body}"
        raise "Instagram auth revoked during #{context} (#{response.status}): #{body}"
      end

      unless response.success?
        raise "Instagram #{context} failed (#{response.status}): #{response.body}"
      end

      body
    end
  end
end
