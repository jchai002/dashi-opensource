# Selects the best background music track for a video based on photo analysis.
# It first avoids the business's most recently used track when another ready
# option exists, then scores tracks against aggregate photo categories and color
# moods with random tiebreaking so the same photos don't always produce the same
# music.
#
# Returns nil if no tracks are available — the video renders silently.
module VideoGenerator
  class MusicSelector
    # @param photo_analysis [Array<Hash>] from VideoGenerator::Analyzer
    # @param business [Business, nil] used to avoid immediate music repeats
    # @return [MusicTrack, nil] best matching track
    def select(photo_analysis, business: nil)
      tracks = MusicTrack.ready.to_a
      return nil if tracks.empty?

      tracks = without_last_used_track(tracks, business)

      # Aggregate mood signals from all photos
      photo_categories = photo_analysis.filter_map { |a| a["category"] }
      photo_colors = photo_analysis.flat_map { |a| Array(a["colors"]) }.uniq

      scored = tracks.map do |track|
        [track, compute_score(track, photo_categories, photo_colors)]
      end

      # Highest score wins; random tiebreaker for variety
      scored.sort_by { |_track, score| [-score, rand] }.first&.first
    end

    private

    def without_last_used_track(tracks, business)
      return tracks unless business && tracks.many?

      last_track_id = business.generated_posts
        .where.not(music_track_id: nil)
        .order(created_at: :desc)
        .limit(1)
        .pick(:music_track_id)
      return tracks unless last_track_id

      filtered_tracks = tracks.reject { |track| track.id == last_track_id }
      filtered_tracks.presence || tracks
    end

    def compute_score(track, photo_categories, photo_colors)
      analysis = track.ai_analysis || {}
      score = 0.0

      # Photo category overlap (strongest signal)
      best_categories = Array(analysis["best_for_photo_categories"])
      score += (photo_categories & best_categories).size * 2.0

      # Color mood overlap
      color_match = Array(analysis["color_mood_match"])
      score += (photo_colors & color_match).size * 1.5

      # Loose mood tag overlap with photo colors
      score += (Array(track.mood_tags) & photo_colors).size * 1.0

      score
    end
  end
end
