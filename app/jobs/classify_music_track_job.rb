# Sends an uploaded music track to the audio AI provider for mood classification.
# Runs async after admin upload so the upload response is instant.
#
# The AI returns structured mood tags, energy/tempo info, and which photo
# categories the track pairs well with. Results are cached on the model
# (ai_analysis + mood_tags + analyzed_at) following the same pattern as
# MediaItem photo analysis caching.
class ClassifyMusicTrackJob < ApplicationJob
  queue_as :default

  def perform(music_track_id)
    track = MusicTrack.find(music_track_id)
    return if track.analyzed?

    provider = AI::ProviderFactory.audio_provider

    audio_data = {
      data: Base64.strict_encode64(track.file.download),
      mime_type: track.file.blob.content_type
    }

    response = provider.draft(
      prompt: "Classify this audio track for use as background music in social media marketing videos.",
      system: system_prompt,
      max_tokens: 8000,
      images: [ audio_data ]
    )

    analysis = extract_json(response.text)

    track.update!(
      ai_analysis: analysis,
      mood_tags: Array(analysis["mood_tags"]),
      analyzed_at: Time.current
    )
  end

  private

  def system_prompt
    <<~SYSTEM
      You are a music analyst. Classify this audio track for use as background music
      in social media marketing videos for small businesses (restaurants, cafes, salons, etc.).
      Describe only what is audible. The upload may be a tone, silence, or other
      non-musical audio; do not invent instruments, vocals, rhythm, or a song genre.

      Return a JSON object with:
      - mood_tags: array of 3-6 descriptive mood/vibe tags (e.g. "warm", "upbeat", "cafe", "acoustic", "modern", "chill")
      - energy: "low", "medium", or "high"
      - tempo: "slow", "medium", or "fast"
      - genre: brief genre label (e.g. "jazz", "lofi", "acoustic", "electronic", "ambient")
      - best_for: array of business/content types this suits (e.g. "restaurant", "cafe", "spa", "retail", "promo")
      - best_for_photo_categories: array from [storefront, interior, food_closeup, food_plated, product, team_photo, customer, event, signage, menu, process, before_after, lifestyle]
      - color_mood_match: array of visual mood descriptors this pairs with (e.g. "warm", "bright", "dark", "cool", "earthy", "vibrant", "muted", "golden")
      - description: 1-sentence description of the track's character

      Return ONLY valid JSON. No markdown fences, no explanation.
    SYSTEM
  end

  def extract_json(text)
    cleaned = text.strip.sub(/\A```(?:json)?\s*\n?/, "").sub(/\n?\s*```\z/, "")
    JSON.parse(cleaned)
  end
end
