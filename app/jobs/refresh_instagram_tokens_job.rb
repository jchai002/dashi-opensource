# Refreshes long-lived Instagram Business Login tokens before they expire.
#
# IG OAuth tokens expire in 60 days. This job runs daily and refreshes any
# token expiring within 7 days.
#
# On failure, logs a warning. If the token actually becomes invalid, the
# reply adapter's 401/code-190 handling calls revoke!, which stops all
# API calls for that connection.
class RefreshInstagramTokensJob < ApplicationJob
  queue_as :default

  IG_GRAPH_URL = "https://graph.instagram.com"

  def perform
    expiring_connections.find_each do |conn|
      refresh_token(conn)
    end
  end

  private

  # Finds OAuth IG connections with tokens expiring within 7 days.
  # Since expiry lives inside the encrypted JSON blob, we fetch all
  # OAuth IG connections and filter in Ruby, then return an AR relation.
  def expiring_connections
    cutoff = 7.days.from_now

    ids = PlatformConnection
      .active
      .oauth
      .where(platform: "instagram")
      .select(:id, :credentials_blob)
      .filter_map { |conn| conn.id if token_expires_before?(conn, cutoff) }

    PlatformConnection.where(id: ids)
  end

  def token_expires_before?(conn, cutoff)
    expires_at_str = conn.credentials["token_expires_at"]
    return false unless expires_at_str

    Time.parse(expires_at_str) < cutoff
  rescue ArgumentError
    false
  end

  def refresh_token(conn)
    response = ig_graph_conn.get("/refresh_access_token") do |req|
      req.params = {
        grant_type: "ig_refresh_token",
        access_token: conn.access_token
      }
    end

    unless response.success?
      Rails.logger.warn "[IG Token Refresh] Failed for connection #{conn.id}: #{response.status} #{response.body}"
      return
    end

    new_token = response.body["access_token"]
    expires_in = response.body["expires_in"] || 5_184_000
    new_expires_at = (Time.current + expires_in.to_i.seconds).iso8601

    merged = conn.credentials.merge(
      "access_token" => new_token,
      "token_expires_at" => new_expires_at
    )
    conn.update!(credentials_blob: merged.to_json)

    Rails.logger.info "[IG Token Refresh] Refreshed token for connection #{conn.id}, expires #{new_expires_at}"
  rescue StandardError => e
    Rails.logger.warn "[IG Token Refresh] Error refreshing connection #{conn.id}: #{e.message}"
  end

  def ig_graph_conn
    @ig_graph_conn ||= Faraday.new(url: IG_GRAPH_URL) do |f|
      f.request :json
      f.response :json
    end
  end
end
