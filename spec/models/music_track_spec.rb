# Verifies music upload formats and the metadata used by video music selection.
require "rails_helper"

RSpec.describe MusicTrack, type: :model do
  describe "validations" do
    it { is_expected.to validate_presence_of(:name) }

    it "rejects non-audio content types" do
      track = build(:music_track)
      track.file.attach(io: StringIO.new("data"), filename: "doc.pdf", content_type: "application/pdf")
      expect(track).not_to be_valid
      expect(track.errors[:file]).to include(/audio file/)
    end

    it "accepts audio/mpeg" do
      track = build(:music_track)
      expect(track).to be_valid
    end

    it "accepts a real WAV upload identified by Marcel as audio/x-wav" do
      # Two silent PCM samples: a valid RIFF/WAVE header and data chunk.
      wav = "RIFF" + [ 40 ].pack("V") + "WAVEfmt " + [ 16, 1, 1, 16_000, 32_000, 2, 16 ].pack("VvvVVvv") +
        "data" + [ 4 ].pack("V") + "\0\0\0\0"
      track = MusicTrack.new(name: "Synthetic WAV")
      track.file.attach(io: StringIO.new(wav), filename: "tone.wav", content_type: "audio/wav")

      expect(track.file.blob.content_type).to eq("audio/x-wav")
      expect(track).to be_valid
    end
  end

  describe "scopes" do
    let!(:active_analyzed) { create(:music_track, :analyzed, name: "Track A") }
    let!(:active_unanalyzed) { create(:music_track, name: "Track B") }
    let!(:inactive_analyzed) { create(:music_track, :analyzed, :inactive, name: "Track C") }

    it ".active returns only active tracks" do
      expect(MusicTrack.active).to contain_exactly(active_analyzed, active_unanalyzed)
    end

    it ".analyzed returns only analyzed tracks" do
      expect(MusicTrack.analyzed).to contain_exactly(active_analyzed, inactive_analyzed)
    end

    it ".ready returns only active + analyzed tracks" do
      expect(MusicTrack.ready).to contain_exactly(active_analyzed)
    end
  end

  describe "#analyzed?" do
    it "returns true when analyzed_at is set" do
      track = build(:music_track, :analyzed)
      expect(track.analyzed?).to be true
    end

    it "returns false when analyzed_at is nil" do
      track = build(:music_track)
      expect(track.analyzed?).to be false
    end
  end
end
