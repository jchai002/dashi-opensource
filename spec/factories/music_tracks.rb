FactoryBot.define do
  factory :music_track do
    name { "Warm Acoustic" }

    after(:build) do |track|
      track.file.attach(
        io: StringIO.new("fake-audio-data-#{SecureRandom.hex(4)}"),
        filename: "track_#{SecureRandom.hex(4)}.mp3",
        content_type: "audio/mpeg"
      )
    end

    trait :analyzed do
      analyzed_at { Time.current }
      mood_tags { %w[warm acoustic relaxing] }
      ai_analysis do
        {
          "mood_tags" => %w[warm acoustic relaxing],
          "energy" => "low",
          "tempo" => "slow",
          "genre" => "acoustic",
          "best_for" => %w[cafe restaurant],
          "best_for_photo_categories" => %w[food_closeup interior food_plated],
          "color_mood_match" => %w[warm golden earthy],
          "description" => "A warm acoustic guitar piece with a relaxing vibe."
        }
      end
    end

    trait :inactive do
      active { false }
    end
  end
end
