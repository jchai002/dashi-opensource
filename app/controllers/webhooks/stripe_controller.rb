# Receives Stripe subscription webhooks and syncs billing state onto Business.
module Webhooks
  class StripeController < ApplicationController
    skip_before_action :verify_authenticity_token

    def create
      unless verifies_signature? || unsigned_webhooks_allowed?
        Rails.logger.error("[StripeWebhook] STRIPE_WEBHOOK_SECRET must be set to a real signing secret in production.")
        head :bad_request
        return
      end

      event = build_event
      Billing::StripeWebhookHandler.call(event)
      head :ok
    rescue JSON::ParserError, Stripe::SignatureVerificationError => e
      Rails.logger.warn("[StripeWebhook] Rejected webhook: #{e.message}")
      head :bad_request
    end

    private

    def build_event
      payload = request.body.read

      if verifies_signature?
        Stripe::Webhook.construct_event(payload, request.env["HTTP_STRIPE_SIGNATURE"], stripe_webhook_secret)
      else
        Stripe::Event.construct_from(JSON.parse(payload))
      end
    end

    def verifies_signature?
      stripe_webhook_secret.present? && !stripe_webhook_secret.include?("dummy")
    end

    def unsigned_webhooks_allowed?
      !Rails.env.production?
    end

    def stripe_webhook_secret
      ENV["STRIPE_WEBHOOK_SECRET"].to_s
    end
  end
end
