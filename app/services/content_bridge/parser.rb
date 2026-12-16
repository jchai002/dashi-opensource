# Parses raw DOM data extracted by the Chrome extension into structured
# content. Calls the AI provider to interpret the messy DOM payload and
# return clean JSON with title, body, hashtags, author, and media URLs.
# Language-agnostic — preserves whatever language the original post is in.
#
# This service is pure — no DB writes. The calling job (ParseContentJob)
# handles persistence. Same pattern as Brain: build prompts, call provider,
# return structured result.
module ContentBridge
  class Parser
    # Returned by #parse with structured fields + AI metrics.
    Result = Struct.new(:title, :body, :hashtags, :author, :media_urls, :ai_response, keyword_init: true)

    def initialize(provider: Brain.default_provider)
      @provider = provider
    end

    # Parses raw extension data into structured content.
    #
    # @param raw_data [Hash] DOM extraction payload from the Chrome extension
    #   Expected keys: "text", "img_urls", "video_urls", "meta_tags"
    # @param source_platform [String] "xiaohongshu" or "douyin"
    # @return [ContentBridge::Parser::Result]
    def parse(raw_data, source_platform:)
      system = build_system_prompt
      prompt = build_user_prompt(raw_data)

      response = @provider.draft(prompt: prompt, system: system)
      parsed = extract_json(response.text)

      Result.new(
        title: parsed["title"] || "",
        body: parsed["body"] || "",
        hashtags: Array(parsed["hashtags"]),
        author: parsed["author"] || "",
        media_urls: collect_media_urls(parsed, raw_data),
        ai_response: response
      )
    end

    private

    def build_system_prompt()
      <<~SYSTEM
        You are a content parser that extracts structured data from raw DOM extractions of social media posts.

        Given the raw DOM data, extract and return ONLY valid JSON with these fields:
        - "title" (string): the post title or headline
        - "body" (string): the main post text, cleaned up, without hashtags
        - "hashtags" (array of strings): all hashtags without the # prefix
        - "author" (string): the post author's display name
        - "media_urls" (array of strings): any image or video URLs found in the content

        Rules:
        - Preserve the original language of the text — do NOT translate
        - Clean up formatting artifacts (extra whitespace, HTML entities) but preserve the content
        - If a field is not found in the data, use an empty string or empty array
        - Return ONLY the JSON object, no markdown fences, no explanation
      SYSTEM
    end

    def build_user_prompt(raw_data)
      parts = []
      parts << "Post text:\n#{raw_data['text']}" if raw_data["text"].present?
      parts << "Image URLs: #{raw_data['img_urls'].join(', ')}" if raw_data["img_urls"].present?
      parts << "Video URLs: #{raw_data['video_urls'].join(', ')}" if raw_data["video_urls"].present?
      parts << "Meta tags: #{raw_data['meta_tags'].to_json}" if raw_data["meta_tags"].present?
      parts.join("\n\n")
    end

    # AI sometimes wraps JSON in markdown code fences — strip them.
    def extract_json(text)
      cleaned = text.strip
      cleaned = cleaned.sub(/\A```(?:json)?\s*\n?/, "").sub(/\n?\s*```\z/, "")
      JSON.parse(cleaned)
    rescue JSON::ParserError => e
      Rails.logger.error("[ContentBridge::Parser] Failed to parse AI response as JSON: #{e.message}")
      Rails.logger.error("[ContentBridge::Parser] Raw response: #{text}")
      {}
    end

    # Merge media URLs from AI output with raw extraction data as fallback.
    # The AI may miss some URLs, so we ensure the raw ones are included.
    def collect_media_urls(parsed, raw_data)
      urls = Array(parsed["media_urls"])
      urls += Array(raw_data["img_urls"])
      urls += Array(raw_data["video_urls"])
      urls.uniq.select(&:present?)
    end
  end
end
