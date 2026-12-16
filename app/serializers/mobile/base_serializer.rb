# Shared helpers for mobile JSON serializers.
module Mobile
  class BaseSerializer
    def self.render(record, **options)
      return nil if record.nil?

      new(record, **options).as_json
    end

    def self.render_collection(records, **options)
      records.map { |record| render(record, **options) }
    end

    private

    def timestamp(value)
      value&.iso8601
    end
  end
end
