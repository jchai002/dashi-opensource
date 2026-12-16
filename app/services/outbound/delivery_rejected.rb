# Explicit platform rejection, distinct from timeouts or unknown remote outcomes.
module Outbound
  class DeliveryRejected < StandardError
    attr_reader :retryable

    def initialize(message, retryable: false)
      super(message)
      @retryable = retryable
    end
  end
end
