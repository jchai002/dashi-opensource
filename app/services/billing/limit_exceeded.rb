# Raised when a business has consumed its monthly quota for a billing category.
module Billing
  class LimitExceeded < StandardError
    attr_reader :category, :business

    def initialize(business:, category:)
      @business = business
      @category = category.to_s
      super(I18n.t("billing.limit_exceeded.#{@category}", default: I18n.t("billing.limit_exceeded.default")))
    end
  end
end
