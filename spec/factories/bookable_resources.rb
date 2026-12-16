FactoryBot.define do
  factory :bookable_resource do
    business
    sequence(:name) { |n| "Resource #{n}" }
    active { true }

    trait :nail_tech do
      name { "Tammy" }
      service_type { "nail tech" }
      duration_minutes { 60 }
    end

    trait :table do
      name { "Table 1" }
      service_type { "4-seat table" }
      duration_minutes { 60 }
    end

    trait :voided do
      active { false }
    end
  end
end
