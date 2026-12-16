# Enforces monthly plan limits and records billable usage events atomically.
module Billing
  class UsageLimiter
    CUSTOMER_FACING_CATEGORIES = %w[inbox_response content_action].freeze

    class << self
      def allowed?(business, category:, quantity: 1)
        remaining = business.billing_remaining(category)
        remaining.nil? || remaining >= quantity
      end

      def check!(business, category:, quantity: 1)
        return true if allowed?(business, category: category, quantity: quantity)

        raise Billing::LimitExceeded.new(business: business, category: category)
      end

      def consume!(business, category:, source:, quantity: 1, reference: nil, metadata: {})
        category = category.to_s

        business.with_lock do
          check!(business, category: category, quantity: quantity)
          business.billing_usage_events.create!(
            category: category,
            quantity: quantity,
            source: source,
            reference: reference,
            metadata: metadata
          )
        end
      end
    end
  end
end
