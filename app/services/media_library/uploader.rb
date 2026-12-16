# Uploads media files into a business library with per-business deduplication.
module MediaLibrary
  class Uploader
    Result = Struct.new(:items, :new_items, :duplicate_items, :errors, keyword_init: true) do
      def dup_count
        duplicate_items.size
      end

      def new_count
        new_items.size
      end

      def success?
        errors.empty?
      end
    end

    def self.call(business:, files:)
      new(business: business, files: files).call
    end

    def initialize(business:, files:)
      @business = business
      @files = Array(files).flatten.reject(&:blank?)
    end

    def call
      return Result.new(items: [], new_items: [], duplicate_items: [], errors: ["No files provided"]) if files.empty?

      checksums = files.map { |file| compute_checksum(file) }
      existing_by_checksum = business.media_items.where(checksum: checksums).index_by(&:checksum)
      seen_by_checksum = {}
      items = []
      new_items = []
      duplicate_items = []
      errors = []

      ActiveRecord::Base.transaction do
        files.each_with_index do |file, index|
          checksum = checksums[index]
          duplicate = existing_by_checksum[checksum] || seen_by_checksum[checksum]

          if duplicate
            duplicate_items << duplicate
            items << duplicate
            next
          end

          item = business.media_items.new(source: :upload, checksum: checksum)
          item.file.attach(file)

          if item.save
            seen_by_checksum[checksum] = item
            new_items << item
            items << item
          else
            errors << item.errors.full_messages.to_sentence
          end
        end
      end

      Result.new(items: items, new_items: new_items, duplicate_items: duplicate_items, errors: errors)
    end

    private

    attr_reader :business, :files

    def compute_checksum(file)
      digest = Digest::MD5.new
      while (chunk = file.read(5.megabytes))
        digest << chunk
      end
      file.rewind
      Base64.strict_encode64(digest.digest)
    end
  end
end
