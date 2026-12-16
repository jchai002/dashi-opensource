# Receives Instagram DM webhooks from the standalone Instagram Business Login app.
# This is separate from Webhooks::MetaController because the IG Business Login
# product uses its own app ID/secret (META_IG_APP_ID / META_IG_APP_SECRET),
# so signature verification and webhook subscriptions are independent.
#
# Payload format is the same as Instagram webhooks through Meta:
#   object: "instagram", entry[].id = IG Business Account ID
#
# GET (verify) handles the one-time subscription challenge.
# POST (create) validates the HMAC signature, looks up the business by
# asset ID via PlatformConnection, and enqueues ProcessWebhookJob.
module Webhooks
  class InstagramController < ApplicationController
    include WebhookSignatureVerification
    skip_before_action :verify_authenticity_token

    # GET /webhooks/instagram — Instagram verification challenge
    def verify
      mode = params["hub.mode"]
      token = params["hub.verify_token"]
      challenge = params["hub.challenge"]

      if mode == "subscribe" && token == ig_verify_token
        render plain: challenge, status: :ok
      else
        head :forbidden
      end
    end

    # POST /webhooks/instagram — incoming Instagram DMs
    def create
      unless valid_hub_signature?(ig_app_secret)
        head :unauthorized
        return
      end

      payload = JSON.parse(request.raw_post)
      asset_id = payload.dig("entry", 0, "id")

      connection = PlatformConnection.active.find_by(platform: "instagram", platform_asset_id: asset_id)

      unless connection
        Rails.logger.warn "[IG Webhook] No PlatformConnection for instagram asset_id=#{asset_id}"
        head :ok
        return
      end

      unless connection.monitored?
        Rails.logger.info "[IG Webhook] Ignoring unmonitored instagram asset_id=#{asset_id}"
        head :ok
        return
      end

      webhook_type = detect_webhook_type(payload)
      ProcessWebhookJob.perform_later(connection.business_id, "instagram", payload, webhook_type)
      head :ok
    end

    private

    # Instagram comment webhooks arrive as changes[].field=="comments".
    # DMs arrive as entry[].messaging[].
    def detect_webhook_type(payload)
      entry = payload.dig("entry", 0) || {}
      changes = entry["changes"] || []
      changes.each do |change|
        return "comment" if change["field"] == "comments"
      end
      "dm"
    end

    def ig_verify_token
      ENV.fetch("META_IG_VERIFY_TOKEN") { Rails.application.credentials.dig(:meta_ig_verify_token) }
    end

    def ig_app_secret
      ENV.fetch("META_IG_APP_SECRET") { Rails.application.credentials.dig(:meta_ig_app_secret) }
    end
  end
end
