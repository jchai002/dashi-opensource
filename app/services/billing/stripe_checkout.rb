# Creates Stripe Checkout sessions for upgrading a business to the Pro plan.
module Billing
  class StripeCheckout
    class NotConfigured < StandardError; end

    BRANDING_SETTINGS = {
      background_color: "#f0eae6",
      button_color: "#E8735A"
    }.freeze

    def self.configured?(price_id: ENV["STRIPE_PRO_PRICE_ID"])
      ENV["STRIPE_SECRET_KEY"].present? &&
        price_id.present? &&
        !ENV["STRIPE_SECRET_KEY"].include?("dummy") &&
        !price_id.include?("dummy")
    end

    def self.create_session(business:, success_url:, cancel_url:, price_id: ENV["STRIPE_PRO_PRICE_ID"], metadata: {})
      raise NotConfigured unless configured?(price_id: price_id)

      checkout_metadata = { business_id: business.id.to_s }.merge(metadata)

      params = {
        mode: "subscription",
        client_reference_id: business.id.to_s,
        line_items: [ { price: price_id, quantity: 1 } ],
        success_url: success_url,
        cancel_url: cancel_url,
        branding_settings: BRANDING_SETTINGS,
        metadata: checkout_metadata,
        subscription_data: {
          metadata: checkout_metadata
        }
      }
      if business.stripe_customer_id.present?
        params[:customer] = business.stripe_customer_id
      elsif business.user&.email.present?
        params[:customer_email] = business.user.email
      end

      Stripe::Checkout::Session.create(params)
    end
  end
end
