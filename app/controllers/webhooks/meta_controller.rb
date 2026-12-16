# Receives Facebook Messenger, Instagram DM, and comment webhooks from Meta.
# The "object" field distinguishes platforms:
#   "page"      → Facebook (DMs via entry[].messaging, comments via entry[].changes)
#   "instagram" → Instagram (DMs via entry[].messaging, comments via entry[].changes)
#
# GET (verify) handles the one-time subscription challenge.
# POST (create) validates the HMAC signature, looks up the business by
# asset ID via PlatformConnection, and enqueues ProcessWebhookJob.
# CSRF is skipped because Meta can't send Rails authenticity tokens.
module Webhooks
  class MetaController < ApplicationController
    include WebhookSignatureVerification
    skip_before_action :verify_authenticity_token

    # GET /webhooks/meta — Meta verification challenge
    def verify
      mode = params["hub.mode"]
      token = params["hub.verify_token"]
      challenge = params["hub.challenge"]

      if mode == "subscribe" && token == meta_verify_token
        render plain: challenge, status: :ok
      else
        head :forbidden
      end
    end

    # POST /webhooks/meta — incoming DMs or comments from Facebook/Instagram
    def create
      unless valid_hub_signature?(meta_app_secret)
        head :unauthorized
        return
      end

      payload = JSON.parse(request.raw_post)
      object_type = payload["object"]
      asset_id = payload.dig("entry", 0, "id")

      Rails.logger.info "[Meta Webhook] Received: object=#{object_type}, asset_id=#{asset_id}, has_messaging=#{payload.dig('entry', 0, 'messaging').present?}, is_echo=#{payload.dig('entry', 0, 'messaging', 0, 'message', 'is_echo')}"

      platform = object_type == "instagram" ? "instagram" : "facebook"
      webhook_type = detect_webhook_type(payload)

      connection = PlatformConnection.active.find_by(platform: platform, platform_asset_id: asset_id)

      # For Instagram comments, the asset_id might match a Facebook connection
      # since IG webhooks come through the Page subscription
      if connection.nil? && platform == "instagram"
        connection = PlatformConnection.active.find_by(platform: "facebook", platform_asset_id: asset_id)
        platform = "instagram" if connection # Keep instagram platform for adapter routing
      end

      unless connection
        Rails.logger.warn "[Meta Webhook] No PlatformConnection for #{platform} asset_id=#{asset_id}"
        head :ok
        return
      end

      unless connection.monitored?
        Rails.logger.info "[Meta Webhook] Ignoring unmonitored #{platform} asset_id=#{asset_id}"
        head :ok
        return
      end

      ProcessWebhookJob.perform_later(connection.business_id, platform, payload, webhook_type)
      head :ok
    end

    private

    # Detect whether this webhook contains DM events or comment events.
    # Facebook comments arrive as changes[].field=="feed" with value.item=="comment".
    # Instagram comments arrive as changes[].field=="comments".
    # DMs arrive as entry[].messaging[].
    def detect_webhook_type(payload)
      entry = payload.dig("entry", 0) || {}
      changes = entry["changes"] || []

      changes.each do |change|
        field = change["field"]
        return "comment" if field == "feed" && change.dig("value", "item") == "comment"
        return "comment" if field == "comments"
      end

      "dm"
    end

    def meta_verify_token
      ENV.fetch("META_VERIFY_TOKEN") { Rails.application.credentials.dig(:meta_verify_token) }
    end

    def meta_app_secret
      ENV.fetch("META_APP_SECRET") { Rails.application.credentials.dig(:meta_app_secret) }
    end
  end
end
