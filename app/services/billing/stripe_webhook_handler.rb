# Applies Stripe subscription webhook events to Dashi business billing state.
module Billing
  class StripeWebhookHandler
    def self.call(event)
      new(event).call
    end

    def initialize(event)
      @event = event
    end

    def call
      case event.type
      when "checkout.session.completed"
        handle_checkout_completed(event.data.object)
      when "customer.subscription.created", "customer.subscription.updated"
        handle_subscription(event.data.object)
      when "customer.subscription.deleted"
        handle_subscription_deleted(event.data.object)
      end
    end

    private

    attr_reader :event

    def handle_checkout_completed(session)
      business = Business.find_by(id: session.client_reference_id || session.metadata&.business_id)
      return unless business

      business.assign_attributes(
        stripe_customer_id: session.customer,
        stripe_subscription_id: session.subscription,
        subscription_status: "active",
        plan_tier: "pro"
      )
      business.apply_plan_defaults_for_tier
      business.save!
      refresh_subscription!(business, session.subscription)
    end

    def handle_subscription(subscription)
      business = business_for(subscription)
      return unless business

      business.update_from_stripe_subscription!(subscription)
    end

    def handle_subscription_deleted(subscription)
      business = business_for(subscription)
      return unless business

      business.assign_attributes(
        plan_tier: "free",
        subscription_status: "canceled",
        stripe_subscription_id: subscription.id,
        billing_period_started_at: nil,
        billing_period_ends_at: nil
      )
      business.apply_plan_defaults_for_tier
      business.save!
    end

    def refresh_subscription!(business, subscription_id)
      return if subscription_id.blank?

      subscription = Stripe::Subscription.retrieve(subscription_id)
      business.update_from_stripe_subscription!(subscription)
    rescue Stripe::StripeError => e
      Rails.logger.warn("[StripeWebhook] Could not refresh subscription #{subscription_id}: #{e.message}")
      business.apply_plan_defaults_for_tier
      business.save!
    end

    def business_for(subscription)
      Business.find_by(stripe_subscription_id: subscription.id) ||
        Business.find_by(stripe_customer_id: subscription.customer) ||
        Business.find_by(id: subscription.metadata&.business_id)
    end
  end
end
