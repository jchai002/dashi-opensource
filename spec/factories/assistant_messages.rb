FactoryBot.define do
  factory :assistant_message do
    business
    role { "assistant" }
    content { "Welcome! What's the name of your business?" }

    trait :user_message do
      role { "user" }
      content { "It's called Test Nail Salon" }
    end
  end
end
