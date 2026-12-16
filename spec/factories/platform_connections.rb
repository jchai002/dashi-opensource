FactoryBot.define do
  factory :platform_connection do
    business
    platform { "facebook" }
    sequence(:platform_asset_id) { |n| "asset_#{n}" }
    status { "active" }
    connection_type { "manual" }

    trait :facebook do
      platform { "facebook" }
      sequence(:platform_asset_id) { |n| "page_#{n}" }
      credentials_blob { { access_token: "test_page_token" }.to_json }
      connection_type { "oauth" }
      monitored { true }
      default_posting_target { true }
    end

    trait :instagram do
      platform { "instagram" }
      sequence(:platform_asset_id) { |n| "ig_biz_#{n}" }
      credentials_blob { { access_token: "test_page_token", username: "testhandle" }.to_json }
      connection_type { "oauth" }
      monitored { true }
      default_posting_target { true }
    end

    trait :google do
      platform { "google" }
      sequence(:platform_asset_id) { |n| "locations/#{n}" }
      credentials_blob { { access_token: "test_token", refresh_token: "test_refresh", account_id: "accounts/123" }.to_json }
      connection_type { "oauth" }
      monitored { true }
      default_posting_target { true }
    end
  end
end
