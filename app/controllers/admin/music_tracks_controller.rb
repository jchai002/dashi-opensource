# Admin-only CRUD for background music tracks used in video generation.
# Tracks are stored in object storage and classified by Gemini Flash for
# mood-matching against photo content.
module Admin
  class MusicTracksController < ApplicationController
    before_action :require_admin

    def index
      @tracks = MusicTrack.order(created_at: :desc)
    end

    def create
      files = Array(params[:files]).reject(&:blank?)
      if files.empty?
        redirect_to admin_music_tracks_path, alert: "No files selected."
        return
      end

      count = 0
      files.each do |file|
        name = File.basename(file.original_filename, File.extname(file.original_filename)).titleize
        track = MusicTrack.new(name: name, file: file)
        if track.save
          ClassifyMusicTrackJob.perform_later(track.id)
          count += 1
        end
      end

      redirect_to admin_music_tracks_path,
        notice: "#{count} #{"track".pluralize(count)} uploaded. AI classification in progress."
    end

    def destroy
      track = MusicTrack.find(params[:id])
      track.destroy
      redirect_to admin_music_tracks_path, notice: "Music track deleted."
    end

    def toggle_active
      track = MusicTrack.find(params[:id])
      track.update!(active: !track.active)
      redirect_to admin_music_tracks_path,
        notice: "Track #{track.active? ? 'activated' : 'deactivated'}."
    end

    def reclassify
      track = MusicTrack.find(params[:id])
      track.update!(analyzed_at: nil, ai_analysis: {}, mood_tags: [])
      ClassifyMusicTrackJob.perform_later(track.id)
      redirect_to admin_music_tracks_path, notice: "Re-classifying track..."
    end

    private

    def track_params
      params.permit(files: [])
    end
  end
end
