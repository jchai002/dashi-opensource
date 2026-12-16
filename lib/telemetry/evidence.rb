# Stores opt-in, filtered AI evidence locally, correlated by active trace/span IDs.
require "json"
require "fileutils"
require "pathname"
require "time"
require "opentelemetry-api"

module Telemetry
  class Evidence
    MAX_EVENT_BYTES = 64 * 1024
    RETENTION_SECONDS = 7 * 24 * 60 * 60
    FILTERED = "[FILTERED]"
    OMIT_KEYS = /authorization|api.?key|password|secret|token|signature|\Adata\z|\Aheaders\z/i

    def self.enabled?
      ENV["AI_EVIDENCE_ENABLED"] == "true" && ENV["OTEL_ENABLED"] == "true" && ENV["OTEL_SDK_DISABLED"] != "true"
    end

    def self.directory
      Pathname.new(ENV.fetch("AI_EVIDENCE_DIR") { Rails.root.join("log/ai_evidence").to_s })
    end

    # Never mutate model history: signed turns must still reach the provider intact.
    def self.filter(value, depth = 0)
      return "[DEPTH LIMIT]" if depth > 20
      case value
      when Hash
        return "[THOUGHT OMITTED]" if %w[thought thinking encrypted_thought redacted_thinking].include?((value[:type] || value["type"]).to_s)
        parameters = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters).filter(value)
        parameters.to_h do |key, item|
          [key.to_s, key.to_s.match?(OMIT_KEYS) ? FILTERED : filter(item, depth + 1)]
        end
      when Array then value.first(200).map { |item| filter(item, depth + 1) }
      when String
        # Tool results and structured model answers can contain JSON-encoded secrets.
        if value.lstrip.start_with?("{", "[")
          begin
            return JSON.generate(filter(JSON.parse(value), depth + 1))
          rescue JSON::ParserError
            # Ordinary prose beginning with a bracket still follows text filtering.
          end
        end
        credentials = ENV.select { |key, item| key.match?(/KEY|SECRET|TOKEN|PASSWORD/) && item.length >= 8 }.values
        text = credentials.reduce(value) { |item, credential| item.gsub(credential, FILTERED) }
        text.gsub(/data:[^\s"']+/i, "[MEDIA OMITTED]")
          .gsub(%r{https?://[^\s"'<>]+}, "[URL OMITTED]")
          .gsub(/\bBearer\s+\S+/i, "Bearer #{FILTERED}")
          .gsub(/\b(?:api[_-]?key|password|secret|token)\s*[:=]\s*\S+/i, FILTERED)
          .gsub(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/i, "[EMAIL]")
          .gsub(/(?<![\w-])\+?\d[\d(). -]{6,}\d(?![\w-])/) { |number| number.match?(/\A\d{4}-\d{2}-\d{2}\z/) ? number : "[NUMBER]" }
          .slice(0, 16_384)
      when Numeric, true, false, nil then value
      else "[#{value.class.name}]"
      end
    end

    def self.write(event, payload)
      return unless enabled?
      context = OpenTelemetry::Trace.current_span.context
      return unless context.valid?
      record = { timestamp: Time.now.utc.iso8601(6), event: event, trace_id: context.hex_trace_id,
        span_id: context.hex_span_id, revision: ENV["APP_REVISION"], payload: filter(payload) }
      if JSON.generate(record).bytesize > MAX_EVENT_BYTES
        record[:payload] = { truncated: true, reason: "event exceeds #{MAX_EVENT_BYTES} bytes" }
      end
      line = JSON.generate(record) + "\n"
      FileUtils.mkdir_p(directory, mode: 0o700)
      File.open(directory.join(".lock"), File::RDWR | File::CREAT, 0o600) do |lock|
        lock.flock(File::LOCK_EX)
        prune_locked!(incoming_bytes: line.bytesize)
        File.open(directory.join("#{context.hex_trace_id}.jsonl"), File::WRONLY | File::APPEND | File::CREAT, 0o600) { |file| file.write(line) }
      end
    rescue StandardError => error
      # Telemetry failures must not change application execution or expose payloads.
      Rails.logger.warn("AI evidence write failed (#{error.class.name})")
      nil
    end

    def self.prune!
      return unless directory.directory?
      File.open(directory.join(".lock"), File::RDWR | File::CREAT, 0o600) do |lock|
        lock.flock(File::LOCK_EX)
        prune_locked!(incoming_bytes: 0)
      end
    end

    def self.prune_locked!(incoming_bytes:)
      files = directory.glob("*.jsonl").sort_by(&:mtime)
      files.delete_if do |path|
        expired = path.mtime < Time.now - RETENTION_SECONDS
        path.delete if expired
        expired
      end
      budget = [ENV.fetch("AI_EVIDENCE_MAX_BYTES", "104857600").to_i, MAX_EVENT_BYTES * 2].max
      size = files.sum(&:size) + incoming_bytes
      files.each do |path|
        break if size <= budget
        size -= path.size
        path.delete
      end
    end
    private_class_method :prune_locked!
  end
end
