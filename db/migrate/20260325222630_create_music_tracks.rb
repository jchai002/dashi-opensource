# Music tracks stored in object storage with AI-classified mood metadata.
# Used by MusicSelector to match background music to video content based
# on photo analysis (categories, colors, mood).
class CreateMusicTracks < ActiveRecord::Migration[8.1]
  def change
    create_table :music_tracks do |t|
      t.string :name, null: false
      t.jsonb :mood_tags, default: []
      t.jsonb :ai_analysis, default: {}
      t.datetime :analyzed_at
      t.float :duration_seconds
      t.boolean :active, default: true, null: false
      t.timestamps
    end

    add_index :music_tracks, :active
    add_index :music_tracks, :mood_tags, using: :gin

    add_reference :generated_posts, :music_track, foreign_key: true, null: true
  end
end
