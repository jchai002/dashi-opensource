# Creates Stripe Customer Portal sessions so owners can manage subscriptions.
module Billing
  class StripePortal
    class NotConfigured < StandardError; end
    class MissingCustomer < StandardError; end

    def self.configured?
      ENV["STRIPE_SECRET_KEY"].present? && !ENV["STRIPE_SECRET_KEY"].include?("dummy")
    end

    def self.create_session(business:, return_url:)
      raise NotConfigured unless configured?
      raise MissingCustomer if business.stripe_customer_id.blank?

      params = {
        customer: business.stripe_customer_id,
        return_url: return_url
      }
      params[:configuration] = portal_configuration_id if portal_configuration_id.present?

      Stripe::BillingPortal::Session.create(params)
    end

    def self.portal_configuration_id
      value = ENV["STRIPE_PORTAL_CONFIGURATION_ID"].to_s
      return if value.blank? || value.include?("dummy")

      value
    end
  end
end
