FactoryBot.define do
  factory :billing_usage_event do
    business
    category { "inbox_response" }
    quantity { 1 }
    source { "spec" }
    metadata { {} }
  end
end
