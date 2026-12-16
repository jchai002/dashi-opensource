FactoryBot.define do
  factory :message do
    conversation
    direction { :inbound }
    sequence(:platform_message_id) { |n| "mid_#{n}" }
    content { "Do you do gel extensions? How much?" }
    status { :pending_draft }

    trait :with_draft do
      ai_draft { "Yes, we offer gel manicures for $35. Would you like to book an appointment?" }
      ai_provider { "claude-sonnet-4-5-20250514" }
      ai_latency_ms { 850 }
      ai_input_tokens { 320 }
      ai_output_tokens { 45 }
      ai_cost_cents { 0.0164 }
      confidence_score { 0.9 }
      status { :pending_approval }
    end

    trait :approved do
      with_draft
      status { :approved }
    end

    trait :revising do
      with_draft
      status { :revising }
      owner_response { "Yes! Gel manicures are $35. Walk-ins welcome today!" }
    end

    trait :expired do
      with_draft
      status { :expired }
    end
  end
end
