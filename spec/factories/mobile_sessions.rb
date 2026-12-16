# Builds mobile bearer-token session records for API authentication specs.
FactoryBot.define do
  factory :mobile_session do
    user
    sequence(:token_digest) { |n| MobileSession.digest_token("factory-mobile-token-#{n}") }
    device_name { "iPhone" }
    user_agent { "DashiMobile/1.0" }
    last_used_at { Time.current }

    trait :revoked do
      revoked_at { Time.current }
    end
  end
end
