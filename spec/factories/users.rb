FactoryBot.define do
  factory :user do
    sequence(:email) { |n| "user#{n}@example.com" }
    name { "Test User" }
    provider { "google" }
    sequence(:uid) { |n| "uid_#{n}" }
    avatar_url { "https://example.com/avatar.png" }

    trait :email_provider do
      provider { "email" }
      sequence(:email) { |n| "email_user#{n}@example.com" }
      uid { email }
      password { "password123" }
      password_confirmation { "password123" }
      confirmed_at { Time.current }
    end

    trait :unconfirmed do
      confirmed_at { nil }
      confirmation_token { SecureRandom.urlsafe_base64(32) }
    end
  end
end
