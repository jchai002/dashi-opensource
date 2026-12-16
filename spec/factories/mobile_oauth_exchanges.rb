# Builds one-time OAuth exchange codes for mobile sign-in specs.
FactoryBot.define do
  factory :mobile_oauth_exchange do
    user
    provider { "google" }
    redirect_uri { "dashi://oauth/callback" }
    sequence(:code_digest) { |n| MobileOauthExchange.digest_code("factory-oauth-code-#{n}") }
    device_name { "iPhone" }
    user_agent { "DashiMobile/1.0" }
    expires_at { 10.minutes.from_now }

    trait :consumed do
      consumed_at { Time.current }
    end

    trait :expired do
      expires_at { 1.minute.ago }
    end
  end
end
