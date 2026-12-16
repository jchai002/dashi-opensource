# One-time migration of static MP3 files from video_renderer/public/music/
# into MusicTrack records with ActiveStorage attachments. Triggers AI
# classification for each track after import.
#
# Usage: rails music_tracks:seed
namespace :music_tracks do
  desc "Import existing static music files into MusicTrack records"
  task seed: :environment do
    music_dir = Rails.root.join("video_renderer/public/music")
    files = Dir.glob(music_dir.join("*.mp3"))

    if files.empty?
      puts "No MP3 files found in #{music_dir}"
      next
    end

    files.each do |path|
      name = File.basename(path, ".mp3").titleize.tr("_", " ")
      track = MusicTrack.find_or_initialize_by(name: name)

      if track.persisted? && track.file.attached?
        puts "Skipped (already exists): #{name}"
        next
      end

      track.file.attach(
        io: File.open(path, "rb"),
        filename: File.basename(path),
        content_type: "audio/mpeg"
      )
      track.save!

      ClassifyMusicTrackJob.perform_later(track.id)
      puts "Imported: #{name} — classification queued"
    end
  end
end
