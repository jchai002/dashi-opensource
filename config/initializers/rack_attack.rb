# Rate limiting for auth endpoints and API access.
# Uses Rack::Attack with the Rails cache store (Solid Cache in production).
class Rack::Attack
  # -- Throttles ---------------------------------------------------------------

  # Login: 5 attempts per email per 15 minutes
  throttle("login/email", limit: 5, period: 15.minutes) do |req|
    if req.path == "/login" && req.post?
      req.params["email"].to_s.downcase.strip.presence
    end
  end

  # Login: 20 attempts per IP per 15 minutes
  throttle("login/ip", limit: 20, period: 15.minutes) do |req|
    req.ip if req.path == "/login" && req.post?
  end

  # Password reset: 5 requests per IP per hour
  throttle("password_reset/ip", limit: 5, period: 1.hour) do |req|
    req.ip if req.path == "/forgot-password" && req.post?
  end

  # Registration: 5 signups per IP per hour
  throttle("registration/ip", limit: 5, period: 1.hour) do |req|
    req.ip if req.path == "/signup" && req.post?
  end

  # Content Bridge API: 60 requests per minute per IP
  throttle("api/ip", limit: 60, period: 1.minute) do |req|
    req.ip if req.path.start_with?("/api/cb")
  end

  # -- Responses ----------------------------------------------------------------

  self.throttled_responder = lambda do |req|
    retry_after = (req.env["rack.attack.match_data"] || {})[:period]
    [
      429,
      { "Content-Type" => "application/json", "Retry-After" => retry_after.to_s },
      [{ error: "Rate limit exceeded. Try again later." }.to_json]
    ]
  end
end
