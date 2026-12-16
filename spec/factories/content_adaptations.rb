FactoryBot.define do
  factory :content_adaptation do
    cross_post
    target_platform { "facebook" }
    status { :pending }

    trait :ready do
      status { :ready }
      post_body { "Best Sichuan food in the Bay Area! Must-try: twice-cooked pork, mapo tofu." }
      hashtags { %w[BayAreaFood SichuanCuisine CupertinoEats FoodRecommendation] }
      ai_provider { "gemini-2.5-flash-lite" }
      ai_latency_ms { 900 }
      ai_input_tokens { 400 }
      ai_output_tokens { 250 }
      ai_cost_cents { 0.014 }
    end

    trait :posted do
      ready
      status { :posted }
      posted_at { Time.current }
    end

    trait :with_owner_edit do
      ready
      owner_edited_text { "Amazing Sichuan spot in Cupertino! The twice-cooked pork is incredible." }
    end

    trait :tiktok do
      target_platform { "tiktok" }
    end

    trait :instagram do
      target_platform { "instagram" }
    end
  end
end
