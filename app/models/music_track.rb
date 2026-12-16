# A background music track stored in object storage with AI-classified
# mood metadata. Admin uploads tracks, Gemini Flash classifies them, and the
# MusicSelector service matches tracks to video content based on photo analysis.
#
# Mood classification includes tags, energy level, genre, and which photo
# categories/color moods the track pairs well with — enabling automatic
# music-to-content matching in the video generation pipeline.
class MusicTrack < ApplicationRecord
  has_many :generated_posts, dependent: :nullify

  MAX_FILE_SIZE = 15.megabytes
  # Marcel identifies valid WAV uploads as audio/x-wav on some systems.
  ALLOWED_CONTENT_TYPES = %w[audio/mpeg audio/mp3 audio/wav audio/x-wav audio/ogg].freeze

  has_one_attached :file

  validates :name, presence: true
  validate :acceptable_file

  scope :active, -> { where(active: true) }
  scope :analyzed, -> { where.not(analyzed_at: nil) }
  scope :ready, -> { active.analyzed }

  def analyzed?
    analyzed_at.present?
  end

  private

  def acceptable_file
    return unless file.attached?

    unless file.blob.content_type.in?(ALLOWED_CONTENT_TYPES)
      errors.add(:file, "must be an audio file (MP3, WAV, or OGG)")
    end

    if file.blob.byte_size > MAX_FILE_SIZE
      errors.add(:file, "must be less than #{ActiveSupport::NumberHelper.number_to_human_size(MAX_FILE_SIZE)}")
    end
  end
end
