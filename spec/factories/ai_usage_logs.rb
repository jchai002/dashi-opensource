FactoryBot.define do
  factory :ai_usage_log do
    business
    add_attribute(:caller) { "brain.handle_inbound" }
    ai_provider { "gemini-2.5-pro" }
    input_tokens { 100 }
    output_tokens { 50 }
    cost_cents { 0.01 }
    latency_ms { 500 }
  end
end
