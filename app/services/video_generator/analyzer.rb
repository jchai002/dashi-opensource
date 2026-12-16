# Sends photos to the default AI vision provider for analysis. Each photo is classified
# by category (storefront, food_closeup, team, etc.), scored for quality, and
# annotated with visual features (colors, orientation, text overlay safety).
#
# Supports two input modes:
# 1. Media items (preferred) — reads from media_item.file.blob, caches results
#    on media_item.ai_analysis so the same photo is never re-analyzed.
# 2. Raw ActiveStorage attachments (legacy) — no caching.
#
# Uses batch mode: all photos in one API request to minimize cost and latency.
# Returns an array of analysis hashes matching the photo indices.
#
# Pure service — no DB writes except caching on media_items. The calling job
# handles persistence on the generated post.
module VideoGenerator
  class Analyzer
    CATEGORIES = %w[
      storefront interior food_closeup food_plated product
      team_photo customer event signage menu process
      before_after lifestyle
    ].freeze

    Result = Struct.new(:analyses, :ai_response, keyword_init: true)

    def initialize(provider: nil)
      @provider = provider || AI::ProviderFactory.default_provider
    end

    # Analyzes media items, using cached analysis when available.
    # Only sends un-analyzed items to the AI, then merges cached + fresh results.
    #
    # @param media_items [Array<MediaItem>] ordered media items to analyze
    # @return [VideoGenerator::Analyzer::Result]
    def analyze_media_items(media_items)
      cached = []
      to_analyze = []
      index_map = {} # maps position in to_analyze → original index

      media_items.each_with_index do |item, i|
        if item.analyzed? && item.ai_analysis.present?
          cached << item.ai_analysis.merge("index" => i)
        else
          index_map[to_analyze.size] = i
          to_analyze << item
        end
      end

      # If everything is cached, return immediately with a nil ai_response
      if to_analyze.empty?
        return Result.new(
          analyses: cached.sort_by { |a| a["index"] },
          ai_response: AI::Response.new(
            text: "[]", model: "cached", latency_ms: 0,
            input_tokens: 0, output_tokens: 0, cost_cents: 0
          )
        )
      end

      # Analyze the uncached items
      blobs = to_analyze.map { |item| item.file.blob }
      system = build_system_prompt
      prompt = build_user_prompt(blobs)
      images = build_image_parts(blobs)

      response = @provider.draft(prompt: prompt, system: system, max_tokens: 4000, images: images)
      fresh_analyses = extract_json(response.text)

      # Cache results back on each media item and remap indices
      all_analyses = cached.dup
      fresh_analyses.each_with_index do |analysis, batch_idx|
        original_idx = index_map[batch_idx] || batch_idx
        remapped = analysis.merge("index" => original_idx)
        all_analyses << remapped

        # Cache on the media item
        item = to_analyze[batch_idx]
        if item
          item.update!(ai_analysis: analysis, analyzed_at: Time.current)
        end
      end

      Result.new(
        analyses: all_analyses.sort_by { |a| a["index"] },
        ai_response: response
      )
    end

    # Legacy: analyzes raw ActiveStorage attachments (no caching).
    #
    # @param photos [Array<ActiveStorage::Attached>] uploaded photo attachments
    # @return [VideoGenerator::Analyzer::Result]
    def analyze(photos)
      system = build_system_prompt
      prompt = build_user_prompt(photos)
      images = build_image_parts(photos)

      response = @provider.draft(prompt: prompt, system: system, max_tokens: 4000, images: images)
      analyses = extract_json(response.text)

      Result.new(analyses: analyses, ai_response: response)
    end

    private

    def build_system_prompt
      <<~SYSTEM
        You are a photo analyst for social media video creation. Analyze each photo
        and return structured data about its content, quality, and composition.

        For each photo, provide:
        - index: the 0-based index of the photo in the batch
        - category: one of #{CATEGORIES.join(', ')}
        - subject: brief description of what's in the photo (1 sentence)
        - quality_score: 0.0 to 1.0 rating of photo quality (sharpness, lighting, composition)
        - colors: array of 2-4 dominant color/mood descriptors (e.g. "warm", "red", "wood", "bright")
        - orientation: "landscape", "portrait", or "square"
        - text_overlay_safe: boolean — true if there's a clear area for text overlay
        - notes: any useful observations for video composition

        Return ONLY a valid JSON array. No markdown fences, no explanation.
      SYSTEM
    end

    def build_user_prompt(photos)
      parts = [ "Analyze these #{photos.size} photos for a social media slideshow video:\n" ]

      photos.each_with_index do |photo, i|
        filename = photo.respond_to?(:filename) ? photo.filename.to_s : "photo_#{i}"
        content_type = photo.respond_to?(:content_type) ? photo.content_type : "image/jpeg"
        parts << "Photo #{i}: #{filename} (#{content_type})"
      end

      parts << "\nReturn a JSON array with one analysis object per photo, ordered by index."
      parts.join("\n")
    end

    # Downloads each photo blob and base64-encodes it for the Gemini vision API.
    def build_image_parts(photos)
      photos.filter_map do |photo|
        blob = photo.respond_to?(:blob) ? photo.blob : photo
        next unless blob.respond_to?(:download)

        {
          data: Base64.strict_encode64(blob.download),
          mime_type: blob.content_type || "image/jpeg"
        }
      rescue => e
        Rails.logger.warn("[VideoGenerator::Analyzer] Failed to download photo: #{e.message}")
        nil
      end
    end

    def extract_json(text)
      cleaned = text.strip
      cleaned = cleaned.sub(/\A```(?:json)?\s*\n?/, "").sub(/\n?\s*```\z/, "")
      JSON.parse(cleaned)
    rescue JSON::ParserError => e
      Rails.logger.error("[VideoGenerator::Analyzer] Failed to parse AI response: #{e.message}")
      []
    end
  end
end
