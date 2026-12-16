FactoryBot.define do
  factory :generated_post do
    business
    platform { "xiaohongshu" }
    status { :analyzing }
    content_type { :slideshow }

    trait :with_analysis do
      status { :planning }
      photo_analysis do
        [
          {
            "index" => 0,
            "category" => "storefront",
            "subject" => "exterior shot of restaurant",
            "quality_score" => 0.85,
            "colors" => %w[warm red wood],
            "orientation" => "landscape",
            "text_overlay_safe" => true,
            "notes" => "good establishing shot"
          },
          {
            "index" => 1,
            "category" => "food_closeup",
            "subject" => "bowl of ramen",
            "quality_score" => 0.92,
            "colors" => %w[warm golden rich],
            "orientation" => "square",
            "text_overlay_safe" => false,
            "notes" => "high quality food shot"
          }
        ]
      end
    end

    trait :ready do
      status { :ready }
      photo_analysis do
        [
          { "index" => 0, "category" => "storefront", "subject" => "exterior", "quality_score" => 0.85 },
          { "index" => 1, "category" => "food_closeup", "subject" => "ramen", "quality_score" => 0.92 }
        ]
      end
      content_spec do
        {
          "slides" => [
            { "type" => "single", "photo_index" => 0, "duration_sec" => 4, "animation" => "ken_burns_zoom_in",
              "text_overlay" => { "text" => "Test Title", "position" => "bottom_center", "style" => "bold_white" } },
            { "type" => "single", "photo_index" => 1, "duration_sec" => 3, "animation" => "ken_burns_pan_left" }
          ],
          "music" => "upbeat_cafe",
          "aspect_ratio" => "9:16",
          "caption" => "A test caption for the video",
          "hashtags" => %w[food ramen],
          "platform" => "xiaohongshu",
          "transition" => "crossfade"
        }
      end
      post_body { "A test caption for the video" }
      hashtags { %w[food ramen] }
      ai_provider { "gemini-2.5-flash" }
      ai_cost_cents { 0.003 }
    end

    trait :photo_post do
      content_type { :photo_post }
    end

    trait :failed do
      status { :failed }
    end

    trait :instagram do
      platform { "instagram" }
    end
  end
end
