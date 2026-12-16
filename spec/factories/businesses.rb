FactoryBot.define do
  factory :business do
    name { "Test Nail Salon" }
    owner_name { "Jane" }
    preferred_language { "en" }
    notification_channel { "sms" }
    sequence(:notification_address) { |n| "+1415555#{n.to_s.rjust(4, '0')}" }
    timezone { "America/Los_Angeles" }
    knowledge_base do
      <<~KB
        # Test Nail Salon
        Nail salon in Fremont, CA

        ## Hours
        Mon-Sat 10am-7pm

        ## Services
        Gel manicure - $35
        Pedicure - $30
      KB
    end

    trait :with_facebook do
      after(:create) do |business|
        create(:platform_connection, :facebook, business: business)
      end
    end

    trait :with_instagram do
      after(:create) do |business|
        create(:platform_connection, :instagram, business: business)
      end
    end

    trait :with_google do
      after(:create) do |business|
        create(:platform_connection, :google, business: business)
      end
    end
  end
end
