FactoryBot.define do
  factory :conversation do
    business
    platform { "facebook" }
    sequence(:platform_conversation_id) { |n| "sender_#{n}" }
    customer_name { "John Smith" }
    customer_platform_id { platform_conversation_id }
    status { :active }
  end
end
