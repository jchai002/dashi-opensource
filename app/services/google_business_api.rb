# HTTP client for Google Business Profile API v4. Handles authentication
# and automatic token refresh on 401. Used by PollGoogleReviewsJob to
# list reviews and by GoogleReplyAdapter to post replies.
# Accepts a PlatformConnection (platform="google") and reads tokens from
# its encrypted credentials blob.
class GoogleBusinessApi
  # Carries the HTTP result so delivery can distinguish rejection from an uncertain outcome.
  class Error < StandardError
    attr_reader :status

    def initialize(status, body)
      @status = status
      super("Google API error (#{status}): #{body}")
    end
  end
  BASE_URL = "https://mybusiness.googleapis.com/v4"

  def initialize(connection)
    @connection = connection
  end

  # Fetches all reviews by paginating through Google's API (50 per page).
  # Returns a single hash with all reviews merged into the "reviews" key.
  def list_reviews
    all_reviews = []
    url = reviews_url
    page_token = nil

    loop do
      paginated_url = page_token ? "#{url}?pageToken=#{page_token}" : url
      response = authenticated_request(:get, paginated_url)
      data = response.body.is_a?(Hash) ? response.body : JSON.parse(response.body)

      all_reviews.concat(data["reviews"] || [])
      page_token = data["nextPageToken"]
      break unless page_token
    end

    { "reviews" => all_reviews }
  end

  def reply_to_review(review_name, comment)
    url = "#{BASE_URL}/#{review_name}/reply"
    authenticated_request(:put, url, { comment: comment })
  end

  def delete_review_reply(review_name)
    url = "#{BASE_URL}/#{review_name}/reply"
    authenticated_request(:delete, url)
  end

  private

  def reviews_url
    account_id = @connection.credentials["account_id"]
    location_id = @connection.platform_asset_id
    "#{BASE_URL}/#{account_id}/#{location_id}/reviews"
  end

  # Makes an authenticated request. On 401, refreshes the token and retries once.
  def authenticated_request(method, url, body = nil, retried: false)
    response = http_connection.public_send(method, url) do |req|
      req.headers["Authorization"] = "Bearer #{@connection.access_token}"
      req.body = body.to_json if body
    end

    if response.status == 401 && !retried
      refresh_token!
      return authenticated_request(method, url, body, retried: true)
    end

    unless response.success?
      raise Error.new(response.status, response.body)
    end

    response
  end

  # Google access tokens expire after 1 hour. This uses the refresh token
  # to get a new access token and persists it to the PlatformConnection.
  def refresh_token!
    response = Faraday.post("https://oauth2.googleapis.com/token") do |req|
      req.body = {
        client_id: ENV.fetch("GOOGLE_CLIENT_ID"),
        client_secret: ENV.fetch("GOOGLE_CLIENT_SECRET"),
        refresh_token: @connection.refresh_token,
        grant_type: "refresh_token"
      }
    end

    unless response.success?
      body = response.body.to_s
      if body.include?("invalid_grant")
        @connection.update!(active: false)
        raise "Google token revoked — connection #{@connection.id} deactivated. Owner must reconnect."
      end
      raise "Google token refresh failed (#{response.status}): #{body}"
    end

    data = JSON.parse(response.body)
    @connection.update_access_token!(data["access_token"])
  end

  def http_connection
    @http_connection ||= Faraday.new do |f|
      f.request :json
      f.response :json
      f.options.open_timeout = 30
      f.options.timeout = 60
    end
  end
end
