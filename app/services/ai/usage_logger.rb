# Logs an AI call to ai_usage_logs for cost and latency tracking.
# Called by Brain, OnboardingService, and content bridge jobs after
# each provider call. One-liner at each callsite.
module AI
  class UsageLogger
    def self.log(business:, caller:, response:)
      AIUsageLog.create!(
        business: business,
        caller: caller,
        ai_provider: response.model,
        input_tokens: response.input_tokens,
        output_tokens: response.output_tokens,
        cost_cents: response.cost_cents,
        latency_ms: response.latency_ms
      )
    rescue => e
      Rails.logger.error "[AI::UsageLogger] Failed to log: #{e.message}"
    end
  end
end
