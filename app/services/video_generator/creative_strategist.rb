# Builds a compact creative brief before the full post planner runs.
# The brief is generated from recent posts so the planner can avoid repeating
# the same hooks, claims, and caption structures.
module VideoGenerator
  class CreativeStrategist
    Result = Struct.new(:strategy, :ai_response, keyword_init: true)

    MAX_TOKENS = 1600
    RETRY_MAX_TOKENS = 3200
    STRATEGY_SCHEMA = {
      type: "OBJECT",
      properties: {
        recent_patterns: { type: "ARRAY", items: { type: "STRING" } },
        avoid_phrases: { type: "ARRAY", items: { type: "STRING" } },
        new_angle: { type: "STRING" },
        why_distinct: { type: "STRING" },
        title_direction: { type: "STRING" },
        caption_outline: { type: "ARRAY", items: { type: "STRING" } },
        tone_notes: { type: "STRING" },
        distinctness_rules: { type: "ARRAY", items: { type: "STRING" } }
      },
      required: %w[
        recent_patterns
        avoid_phrases
        new_angle
        why_distinct
        title_direction
        caption_outline
        tone_notes
        distinctness_rules
      ]
    }.freeze

    def initialize(provider: AI::ProviderFactory.default_provider)
      @provider = provider
    end

    def analyze(photo_analysis:, business:, platform:, content_type:, recent_posts: [],
                feedback: nil, previous_spec: nil, user_prompt: nil)
      system = build_system_prompt(platform, content_type)
      prompt = build_user_prompt(
        photo_analysis,
        business,
        platform,
        content_type,
        recent_posts,
        feedback,
        previous_spec,
        user_prompt
      )

      response = request_strategy(prompt: prompt, system: system, max_tokens: MAX_TOKENS)
      parse_error = nil
      begin
        strategy = normalize_strategy(extract_json(response.text))
        return Result.new(strategy: strategy, ai_response: response)
      rescue JSON::ParserError => e
        parse_error = e
        Rails.logger.warn("[VideoGenerator::CreativeStrategist] Retrying malformed JSON response: #{e.message}")
      end

      retry_response = request_strategy(
        prompt: build_retry_prompt(prompt, response.text, parse_error),
        system: system,
        max_tokens: RETRY_MAX_TOKENS
      )

      begin
        strategy = normalize_strategy(extract_json(retry_response.text))
        Result.new(strategy: strategy, ai_response: combine_responses(response, retry_response))
      rescue JSON::ParserError => retry_error
        log_parse_failure(retry_error, retry_response.text)
        raise "Failed to parse AI creative strategy: #{retry_error.message}"
      end
    end

    private

    def request_strategy(prompt:, system:, max_tokens:)
      @provider.json_draft(
        prompt: prompt,
        system: system,
        max_tokens: max_tokens,
        schema: STRATEGY_SCHEMA
      )
    end

    def build_system_prompt(platform, content_type)
      <<~SYSTEM
        You are a social media creative strategist for #{platform_display_name(platform)}.
        Your job is to prevent repetitive AI-generated posts.

        Analyze recent post titles, captions, and hashtags, then create a compact
        creative brief for ONE new #{content_type} post.

        Do NOT write the final title, final caption, final hashtags, or slide copy.
        The next AI call will write the actual post. You only decide the distinct
        creative direction and repetition constraints.

        Return ONLY valid JSON with these keys:
        - recent_patterns: array of repeated themes/hooks/claims from recent posts
        - avoid_phrases: array of exact phrases or slogan patterns to avoid
        - new_angle: one specific fresh angle for this post
        - why_distinct: short explanation of how this differs from recent posts
        - title_direction: guidance for the title style without writing the title
        - caption_outline: array of 3-5 beats for the caption
        - tone_notes: platform-native tone guidance
        - distinctness_rules: array of concrete rules the writer must follow

        Keep the JSON concise and practical.
        Return a single JSON object only. No markdown, no code fences.
      SYSTEM
    end

    def build_user_prompt(photo_analysis, business, platform, content_type, recent_posts,
                          feedback, previous_spec, user_prompt)
      parts = []
      parts << "Business: #{business.name}"
      parts << "Business context:\n#{truncate_text(business.knowledge_base.presence || 'No specific context available.', 2500)}"
      parts << "Platform: #{platform}"
      parts << "Content type: #{content_type}"
      parts << "\nSelected photo analysis:"
      parts << JSON.pretty_generate(photo_analysis)
      parts << "\nRecent posts to avoid repeating:"
      parts << JSON.pretty_generate(recent_posts.presence || [])

      if user_prompt.present?
        parts << "\nOwner direction:"
        parts << truncate_text(user_prompt, 1000)
      end

      if feedback.present?
        parts << "\nOwner regeneration feedback:"
        parts << truncate_text(feedback, 1000)
      end

      if previous_spec.present?
        parts << "\nPrevious spec being revised:"
        parts << truncate_text(JSON.pretty_generate(previous_spec), 2000)
      end

      parts << <<~TEXT

        Create a strategy that avoids repeating the recent posts while staying truthful
        to the business context and selected photos. Prefer specific, useful angles
        over generic ad slogans.
      TEXT

      parts.join("\n")
    end

    def build_retry_prompt(original_prompt, malformed_response, error)
      <<~PROMPT
        The previous response was invalid JSON and could not be parsed:
        #{error.message}

        Previous malformed response:
        #{truncate_text(malformed_response, 1500)}

        Recreate the creative strategy as valid JSON using the original inputs below.
        Return only the JSON object matching the required schema.

        Original inputs:
        #{original_prompt}
      PROMPT
    end

    def normalize_strategy(strategy)
      raise "AI returned invalid creative strategy" unless strategy.is_a?(Hash)

      strategy = strategy.deep_stringify_keys
      {
        "recent_patterns" => Array(strategy["recent_patterns"]),
        "avoid_phrases" => Array(strategy["avoid_phrases"]),
        "new_angle" => strategy["new_angle"].to_s,
        "why_distinct" => strategy["why_distinct"].to_s,
        "title_direction" => strategy["title_direction"].to_s,
        "caption_outline" => Array(strategy["caption_outline"]),
        "tone_notes" => strategy["tone_notes"].to_s,
        "distinctness_rules" => Array(strategy["distinctness_rules"])
      }
    end

    def extract_json(text)
      cleaned = text.to_s.strip
      cleaned = cleaned.sub(/\A```(?:json)?\s*\n?/, "").sub(/\n?\s*```\z/, "")
      JSON.parse(cleaned)
    end

    def truncate_text(text, max_chars)
      str = text.to_s
      str.length > max_chars ? "#{str[0, max_chars]}..." : str
    end

    def combine_responses(*responses)
      valid_responses = responses.compact
      latest = valid_responses.last

      AI::Response.new(
        text: latest.text,
        model: latest.model,
        latency_ms: valid_responses.sum { |response| response.latency_ms.to_i },
        input_tokens: valid_responses.sum { |response| response.input_tokens.to_i },
        output_tokens: valid_responses.sum { |response| response.output_tokens.to_i },
        cost_cents: valid_responses.sum { |response| response.cost_cents.to_f }.round(4),
        tool_calls: latest.tool_calls,
        finish_reason: latest.finish_reason
      )
    end

    def log_parse_failure(error, text)
      Rails.logger.error("[VideoGenerator::CreativeStrategist] Failed to parse AI response: #{error.message}")
      Rails.logger.error("[VideoGenerator::CreativeStrategist] Raw response (first 500 chars): #{text&.first(500)}")
    end

    def platform_display_name(platform)
      { "xiaohongshu" => "小红书 (Xiaohongshu)", "instagram" => "Instagram",
        "tiktok" => "TikTok", "facebook" => "Facebook" }[platform] || platform
    end
  end
end
