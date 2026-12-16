# A photo (or future video clip) in the business's media library. Uploaded once,
# reusable across multiple generated posts. Stores a cached AI analysis so vision
# models don't re-analyze the same image twice.
#
# Dedup: the controller computes a checksum before save and sets it on the record.
# A unique index on [business_id, checksum] prevents the same file from being
# stored twice per business.
#
# Usage tracking: times_selected counts how often the photo has been picked into a
# generated post; times_posted counts actual publications. platform_post_counts
# tracks per-platform posting (e.g. { "instagram" => 2, "facebook" => 1 }) so the
# auto-scheduler can avoid reposting the same image to the same platform.
class MediaItem < ApplicationRecord
  MAX_FILE_SIZE = 10.megabytes
  ALLOWED_CONTENT_TYPES = %w[image/jpeg image/png image/webp image/gif image/heic image/heif].freeze
  ORIGINAL_THUMBNAIL_CONTENT_TYPES = %w[image/heic image/heif].freeze

  belongs_to :business
  has_many :post_media_items, dependent: :destroy
  has_one_attached :file do |attachable|
    attachable.variant :thumb, resize_to_limit: [400, 400], format: :webp, saver: { quality: 80 }
  end

  # Returns the thumbnail variant if image processing is available (libvips),
  # otherwise falls back to the original file to avoid 500 errors.
  def thumbnail
    return file if original_thumbnail?
    return file unless self.class.variant_processing_available?

    file.variant(:thumb)
  rescue LoadError
    file
  end

  def self.variant_processing_available?
    return true unless Rails.application.config.active_storage.variant_processor == :vips
    return @variant_processing_available unless @variant_processing_available.nil?

    require "vips"
    @variant_processing_available = true
  rescue LoadError
    @variant_processing_available = false
  end

  def original_thumbnail?
    return false unless file.attached?

    file.blob.content_type.in?(ORIGINAL_THUMBNAIL_CONTENT_TYPES)
  end

  def self.reset_variant_processing_available!
    remove_instance_variable(:@variant_processing_available) if instance_variable_defined?(:@variant_processing_available)
  end

  enum :media_type, { image: 0 }
  enum :source, { upload: 0, platform_import: 1 }, prefix: true

  validates :business, presence: true
  validate :acceptable_file

  scope :recent, -> { order(created_at: :desc) }
  scope :unposted, -> { where(times_posted: 0) }
  scope :least_used, -> { order(:times_posted, :times_selected, created_at: :desc) }
  scope :analyzed, -> { where.not(analyzed_at: nil) }
  scope :unanalyzed, -> { where(analyzed_at: nil) }

  # Photos that have never been posted to a specific platform
  scope :unposted_on, ->(platform) {
    where("NOT (platform_post_counts ? :p)", p: platform)
  }

  # True if vision AI has already classified this photo
  def analyzed?
    analyzed_at.present?
  end

  private

  # Validates attached file content type and size so users can't upload
  # arbitrary files or excessively large images.
  def acceptable_file
    return unless file.attached?

    unless file.blob.content_type.in?(ALLOWED_CONTENT_TYPES)
      errors.add(:file,
        I18n.t("activerecord.errors.models.media_item.attributes.file.content_type"))
    end

    if file.blob.byte_size > MAX_FILE_SIZE
      max_human = ActiveSupport::NumberHelper.number_to_human_size(MAX_FILE_SIZE)
      errors.add(:file,
        I18n.t("activerecord.errors.models.media_item.attributes.file.file_size", max: max_human))
    end
  end
end
