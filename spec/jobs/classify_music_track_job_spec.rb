# Verifies that audio classification uses its designated provider and saves metadata.
require "rails_helper"

RSpec.describe ClassifyMusicTrackJob, type: :job do
  let(:track) { create(:music_track, name: "Test Track") }

  let(:ai_response_text) do
    {
      mood_tags: %w[warm relaxing acoustic],
      energy: "low",
      tempo: "slow",
      genre: "acoustic",
      best_for: %w[cafe restaurant],
      best_for_photo_categories: %w[food_closeup interior],
      color_mood_match: %w[warm golden],
      description: "A warm acoustic piece."
    }.to_json
  end

  let(:mock_response) do
    AI::Response.new(
      text: ai_response_text,
      model: "gemini-3.8-flash",
      latency_ms: 500,
      input_tokens: 100,
      output_tokens: 50,
      cost_cents: 0.01
    )
  end

  let(:audio_provider) { instance_double(AI::Provider, draft: mock_response) }

  before { allow(AI::ProviderFactory).to receive(:audio_provider).and_return(audio_provider) }

  it "classifies the track and saves results" do
    described_class.perform_now(track.id)
    track.reload

    expect(track.analyzed?).to be true
    expect(track.mood_tags).to eq(%w[warm relaxing acoustic])
    expect(track.ai_analysis["genre"]).to eq("acoustic")
    expect(track.ai_analysis["energy"]).to eq("low")
    expect(audio_provider).to have_received(:draft).with(
      prompt: a_string_including("Classify this audio track"),
      system: a_string_including("Describe only what is audible"),
      max_tokens: 8000,
      images: [ hash_including(mime_type: "audio/mpeg") ]
    )
  end

  it "skips already-analyzed tracks" do
    track.update!(analyzed_at: Time.current)

    expect(audio_provider).not_to receive(:draft)

    described_class.perform_now(track.id)
  end
end
