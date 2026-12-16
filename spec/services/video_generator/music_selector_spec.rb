require "rails_helper"

RSpec.describe VideoGenerator::MusicSelector do
  subject(:selector) { described_class.new }

  describe "#select" do
    let(:business) { create(:business) }

    context "with no tracks available" do
      it "returns nil" do
        expect(selector.select([])).to be_nil
      end
    end

    context "with analyzed tracks" do
      let!(:food_track) do
        create(:music_track, :analyzed, name: "Food Vibes",
          mood_tags: %w[warm cozy],
          ai_analysis: {
            "best_for_photo_categories" => %w[food_closeup food_plated interior],
            "color_mood_match" => %w[warm golden],
            "mood_tags" => %w[warm cozy]
          })
      end

      let!(:energetic_track) do
        create(:music_track, :analyzed, name: "Energetic",
          mood_tags: %w[energetic bright],
          ai_analysis: {
            "best_for_photo_categories" => %w[event team_photo lifestyle],
            "color_mood_match" => %w[bright vibrant],
            "mood_tags" => %w[energetic bright]
          })
      end

      it "picks the food track for food photos" do
        photo_analysis = [
          { "category" => "food_closeup", "colors" => %w[warm golden] },
          { "category" => "food_plated", "colors" => %w[warm earthy] }
        ]
        expect(selector.select(photo_analysis)).to eq(food_track)
      end

      it "picks the energetic track for event photos" do
        photo_analysis = [
          { "category" => "event", "colors" => %w[bright vibrant] },
          { "category" => "team_photo", "colors" => %w[bright] }
        ]
        expect(selector.select(photo_analysis)).to eq(energetic_track)
      end
    end

    context "when the best matching track was used on the previous post" do
      let!(:food_track) do
        create(:music_track, :analyzed, name: "Food Vibes",
          mood_tags: %w[warm cozy],
          ai_analysis: {
            "best_for_photo_categories" => %w[food_closeup food_plated],
            "color_mood_match" => %w[warm golden]
          })
      end

      let!(:backup_track) do
        create(:music_track, :analyzed, name: "Fresh Backup",
          mood_tags: %w[smooth],
          ai_analysis: {
            "best_for_photo_categories" => %w[lifestyle],
            "color_mood_match" => %w[bright]
          })
      end

      before do
        create(:generated_post, :ready, business: business, music_track: food_track, created_at: 1.hour.ago)
      end

      it "avoids the immediate repeat even when that track has the highest score" do
        photo_analysis = [
          { "category" => "food_closeup", "colors" => %w[warm golden] },
          { "category" => "food_plated", "colors" => %w[warm] }
        ]

        expect(selector.select(photo_analysis, business: business)).to eq(backup_track)
      end

      it "falls back to the last-used track when it is the only ready option" do
        backup_track.update!(active: false)

        expect(selector.select([{ "category" => "food_closeup", "colors" => %w[warm] }], business: business)).to eq(food_track)
      end
    end

    context "with inactive tracks" do
      let!(:inactive_track) { create(:music_track, :analyzed, :inactive, name: "Disabled") }

      it "excludes inactive tracks" do
        photo_analysis = [{ "category" => "food_closeup", "colors" => %w[warm] }]
        expect(selector.select(photo_analysis)).to be_nil
      end
    end

    context "with unanalyzed tracks" do
      let!(:unanalyzed_track) { create(:music_track, name: "Pending") }

      it "excludes unanalyzed tracks" do
        photo_analysis = [{ "category" => "food_closeup", "colors" => %w[warm] }]
        expect(selector.select(photo_analysis)).to be_nil
      end
    end
  end
end
