FactoryBot.define do
  factory :media_item do
    business
    media_type { :image }
    source { :upload }

    after(:build) do |item|
      data = "fake-image-data-#{SecureRandom.hex(4)}"
      item.file.attach(
        io: StringIO.new(data),
        filename: "photo_#{SecureRandom.hex(4)}.jpg",
        content_type: "image/jpeg"
      )
      # Mirror the controller's checksum assignment since the model no longer
      # auto-sets it via callback.
      item.checksum ||= Digest::MD5.base64digest(data)
    end

    trait :analyzed do
      analyzed_at { Time.current }
      ai_analysis do
        {
          category: "food_closeup",
          subject: "a plate of pasta",
          quality_score: 0.85,
          colors: ["warm", "golden"],
          orientation: "landscape",
          text_overlay_safe: true
        }
      end
    end

    trait :used do
      times_selected { 3 }
      times_posted { 1 }
      platform_post_counts { { "instagram" => 1 } }
    end
  end
end
