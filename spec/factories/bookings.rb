FactoryBot.define do
  factory :booking do
    business
    bookable_resource
    customer_name { "Jane Doe" }
    starts_at { 1.day.from_now.beginning_of_hour }
    ends_at { 1.day.from_now.beginning_of_hour + 1.hour }
    status { :confirmed }
    booked_by { "ai" }

    trait :cancelled do
      status { :cancelled }
    end

    trait :completed do
      status { :completed }
    end

    trait :with_contact do
      customer_contact { "510-555-1234" }
    end

    trait :owner_booked do
      booked_by { "owner" }
    end

    trait :generic do
      bookable_resource { nil }
    end
  end
end
