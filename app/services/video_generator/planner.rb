# Takes photo analysis + business KB + target platform and asks AI to plan
# a content composition. Returns a structured JSON spec defining slide order,
# animations, text overlays, music, caption, and hashtags.
#
# If the owner provides a user_prompt, it's included as guidance for the AI.
# If no prompt is given, the AI decides everything on its own.
#
# Platform-aware: 小红书 gets Chinese copy and 小红书-style text overlays,
# Instagram gets English copy and IG-style formatting, etc.
#
# Pure service — no DB writes. The calling job handles persistence.
module VideoGenerator
  class Planner
    Result = Struct.new(:video_spec, :ai_response, keyword_init: true)

    SLIDE_TYPES = %w[single grid_2x1 grid_2x2 split_before_after text_only].freeze
    ANIMATIONS = %w[
      ken_burns_zoom_in ken_burns_zoom_out
      ken_burns_pan_left ken_burns_pan_right
      fade_in fade_in_sequence
      slide_in_left slide_in_right
    ].freeze
    TRANSITIONS = %w[crossfade fade_through_black].freeze

    def initialize(provider: AI::ProviderFactory.default_provider)
      @provider = provider
    end

    # Plans a content composition from photo analysis data.
    #
    # @param photo_analysis [Array<Hash>] from VideoGenerator::Analyzer
    # @param business [Business] for KB context and business type
    # @param platform [String] target platform (xiaohongshu, instagram, tiktok, facebook)
    # @param feedback [String, nil] owner feedback for regeneration
    # @param previous_spec [Hash, nil] the previous spec being revised
    # @param user_prompt [String, nil] owner's custom prompt to guide the AI
    # @return [VideoGenerator::Planner::Result]
    def plan(photo_analysis:, business:, platform:, content_type: "slideshow", feedback: nil,
             previous_spec: nil, user_prompt: nil, creative_strategy: nil, **_ignored)
      system = build_system_prompt(business, platform, photo_count: photo_analysis.size,
                                   content_type: content_type)
      prompt = build_user_prompt(photo_analysis, platform, content_type: content_type,
                                 feedback: feedback,
                                 previous_spec: previous_spec,
                                 user_prompt: user_prompt,
                                 creative_strategy: creative_strategy)

      response = @provider.draft(prompt: prompt, system: system, max_tokens: 8000)
      spec = extract_json(response.text)
      spec["creative_strategy"] = creative_strategy if creative_strategy.present?

      # Music selection: match track mood to photo content instead of AI guessing
      selected_track = MusicSelector.new.select(photo_analysis, business: business)
      spec["music_track_id"] = selected_track&.id
      spec.delete("music") # AI no longer picks music

      Result.new(video_spec: spec, ai_response: response)
    end

    private

    def build_system_prompt(business, platform, photo_count:, content_type: "slideshow")
      is_photo_post = content_type == "photo_post"

      <<~SYSTEM
        You are a social media #{is_photo_post ? "photo post" : "video"} producer. You plan #{is_photo_post ? "photo post" : "slideshow video"} compositions
        from analyzed photos for #{platform_display_name(platform)}.

        Business: #{business.name}
        Business type and context:
        #{business.knowledge_base.presence || "No specific context available."}

        #{platform_guidelines(platform)}

        #{is_photo_post ? photo_post_rules(photo_count) : video_rules}

        Text overlay styles — MIX colors and treatments across slides for visual variety.
        Never use the same style on consecutive slides. Pair bold titles with contrasting label colors.

        Title styles (large, screen-filling):
        - "bold_white": big bold white text — default punchy look
        - "bold_red": big bold red text — urgent, attention-grabbing
        - "bold_yellow": big bold yellow text — bright, energetic
        - "xhs_cover_yellow": extra-thick yellow Chinese cover text with heavy black outline — best for 小红书 covers and bright photos
        - "bold_cyan": big bold cyan text — fresh, modern
        - "bold_coral": big bold coral/orange text — warm, food/lifestyle

        Label styles (smaller supporting text):
        - "label_white": white subtitle/label text
        - "label_yellow": yellow subtitle — pairs with white/red/cyan titles
        - "label_cyan": cyan subtitle — pairs with white/red/yellow titles

        Special styles:
        - "hook_uppercase": giant uppercase hook text for first frames
        - "minimal": clean understated small text
        - "stroke_bold": hollow outlined letters, thick white border — eye-catching
        - "serif_elegant": serif font, warm gold — upscale/elegant businesses

        Container styles (text on colored background):
        - "bar_red": white text on red highlight bar — key phrases, calls to action
        - "bar_yellow": dark text on yellow bar — cheerful, promotional
        - "bar_dark": white text on dark bar — high contrast on any photo
        - "box_pink": dark text on pink box — beauty, cute aesthetic
        - "box_cream": dark text on cream box — cafe, bakery, warm
        - "box_mint": dark text on mint box — fresh, health, nature
        - "outline_white": white text in white border frame — editorial
        - "highlight_underline": yellow text with red underline — emphasis

        Text overlay positions: top_center, bottom_center, center, top_left, top_right, bottom_left, bottom_right

        Readability rules:
        - On bright or busy photos, use high-contrast styles: "xhs_cover_yellow", "bold_yellow", "bold_red", or "bar_dark".
        - For 小红书 Chinese cover text, prefer "xhs_cover_yellow" for the main hook.
        - Avoid small light-colored Chinese text on bright backgrounds.

        text_overlay formats — use EITHER:
        1. Single style: {"text": "some text", "style": "bold_red", "position": "center"}
        2. Multi-segment (mix colors): {"text": [{"text": "line 1", "style": "bold_red"}, {"text": "line 2", "style": "label_yellow"}], "style": "bold_white", "position": "center"}
        Use multi-segment to mix different colors/sizes within one overlay — e.g. a red title line + yellow subtitle.

        Return a JSON object with:
        - slides: array of slide objects (each with type, photo_index or photo_indices, duration_sec, animation, text_overlay or null)
        - aspect_ratio: "9:16" for vertical, "1:1" for square
        - caption: platform-native caption text (#{caption_language(platform)})
        - hashtags: array of hashtag strings without # prefix
        - title: short catchy title for the post#{platform == "xiaohongshu" ? " (REQUIRED for 小红书 — max 20 Chinese characters, punchy and clickbait-y)" : " (REQUIRED — short, punchy, attention-grabbing)"}
        - platform: "#{platform}"
        - transition: default transition type

        Copy variety requirements:
        - If a creative_strategy is provided, follow it closely.
        - Do not repeat hooks, themes, claims, or phrase structures marked as recent patterns.
        - Do not use phrases listed in avoid_phrases.
        - The title and caption must not be identical or near-identical.
        - The caption must not start by repeating the title.

        IMPORTANT: There are exactly #{photo_count} photos available, with indices 0 to #{photo_count - 1}.
        Do NOT use photo_index or photo_indices values >= #{photo_count}.
        Do NOT repeat any photo — each photo_index should appear at most once across all slides.
        #{is_photo_post ? "Use ALL photos, one per slide. Each photo must appear exactly once." : "You don't have to use every photo, but never repeat one."}

        Return ONLY valid JSON. No markdown fences, no explanation.
      SYSTEM
    end

    # Rules for photo posts: one slide per photo, no repeats, no animations.
    def photo_post_rules(photo_count)
      <<~RULES
        PHOTO POST MODE — This is a static image post, NOT a video.
        - Create exactly #{photo_count} slides, one per photo (indices 0 to #{photo_count - 1})
        - Each slide must use a DIFFERENT photo — no repeats
        - Use only "single" slide type
        - Set duration_sec to 3 for all slides (ignored for stills, but required)
        - Set animation to "fade_in" for all slides (ignored for stills, but required)
        - Focus on compelling text overlays — they're the main value-add
        - Not every slide needs text — let some photos speak for themselves
      RULES
    end

    # Rules for video slideshow posts.
    def video_rules
      <<~RULES
        Slide types available: #{SLIDE_TYPES.join(', ')}
        Animations available: #{ANIMATIONS.join(', ')}
        Transitions: #{TRANSITIONS.join(', ')} (default: crossfade at 0.5s)
      RULES
    end

    def build_user_prompt(photo_analysis, platform, content_type: "slideshow", feedback: nil,
                          previous_spec: nil, user_prompt: nil, creative_strategy: nil)
      is_photo_post = content_type == "photo_post"

      if is_photo_post
        parts = [ "Plan a #{photo_analysis.size}-slide photo post from these analyzed photos:\n" ]
        parts << JSON.pretty_generate(photo_analysis)
        parts << "\nUse ALL #{photo_analysis.size} photos, one per slide, in a logical order. "
        parts << "Add text overlays where they enhance the story — not every slide needs text."
      else
        slide_count = "5-7"
        parts = [ "Plan a #{slide_count} slide video from these analyzed photos:\n" ]
        parts << JSON.pretty_generate(photo_analysis)
        parts << "\nCreate an engaging narrative flow. Start with an establishing shot, "
        parts << "build through the best content, end strong. Select the best photos — "
        parts << "you don't need to use all of them."
      end

      # If the owner provided a custom prompt, include it as guidance for the AI
      if user_prompt.present?
        parts << "\n\nThe business owner wants the following direction for this content:"
        parts << user_prompt
        parts << "Use this guidance to shape the caption, hashtags, and composition."
      end

      if creative_strategy.present?
        parts << "\n\nCreative strategy for this generation:"
        parts << JSON.pretty_generate(creative_strategy)
        parts << <<~TEXT

          This strategy was created by analyzing recent posts. Treat it as mandatory.
          Use the new_angle as the central idea. Avoid the recent_patterns and
          avoid_phrases. Follow the caption_outline, title_direction, tone_notes,
          and distinctness_rules when writing the title, caption, hashtags, and
          text overlays.
        TEXT
      end

      # Feedback-based revision: the owner wants changes to a previous plan
      if feedback.present? && previous_spec.present?
        parts << "\n\nThis is a REVISION. Here is the previous plan:"
        parts << JSON.pretty_generate(previous_spec)
        parts << "\nThe owner wants these changes: #{feedback}"
        parts << "Revise the plan according to the owner's feedback. Keep what works, change what they asked for."
      end

      parts.join("\n")
    end

    def platform_guidelines(platform)
      case platform
      when "xiaohongshu"
        <<~GUIDE
          小红书 (Xiaohongshu/RED) guidelines:
          - 5-7 slides, 20-28 seconds total
          - Chinese text overlays with emoji
          - Caption in Chinese, conversational 小红书 style (探店/种草 tone)
          - Popular hashtags in Chinese
          - Vertical 9:16 format
          - Start with a hook slide (attractive title), end with call to action
          - Avoid generic repeated ad slogans; prefer a specific, useful hook
          - Caption must add new information instead of restating the title
        GUIDE
      when "instagram"
        <<~GUIDE
          Instagram Reels guidelines:
          - 5-7 slides, 20-28 seconds total
          - Clean English text overlays
          - Caption in English, concise and engaging
          - Mix of popular and niche hashtags (10-15)
          - Vertical 9:16 format
          - Hook viewers in the first 2 seconds
        GUIDE
      when "tiktok"
        <<~GUIDE
          TikTok guidelines:
          - 5-7 slides, 20-28 seconds total (fast paced)
          - Short punchy text overlays
          - Very short caption (1-2 sentences), casual tone
          - 5-8 trending hashtags
          - Vertical 9:16 format
          - Immediate hook, fast transitions
        GUIDE
      when "facebook"
        <<~GUIDE
          Facebook Reels guidelines:
          - 5-7 slides, 20-28 seconds total
          - Clean text overlays
          - Longer caption OK (2-3 paragraphs), conversational
          - 3-5 hashtags
          - 9:16 vertical or 1:1 square format
        GUIDE
      else
        "Adapt content appropriately for the platform."
      end
    end

    def platform_display_name(platform)
      { "xiaohongshu" => "小红书 (Xiaohongshu)", "instagram" => "Instagram Reels",
        "tiktok" => "TikTok", "facebook" => "Facebook Reels" }[platform] || platform
    end

    def caption_language(platform)
      platform == "xiaohongshu" ? "Chinese" : "English"
    end

    def extract_json(text)
      cleaned = text.strip
      cleaned = cleaned.sub(/\A```(?:json)?\s*\n?/, "").sub(/\n?\s*```\z/, "")
      parsed = JSON.parse(cleaned)
      raise "AI returned empty or invalid spec (no slides)" unless parsed.is_a?(Hash) && parsed["slides"].present?
      parsed
    rescue JSON::ParserError => e
      Rails.logger.error("[VideoGenerator::Planner] Failed to parse AI response: #{e.message}")
      Rails.logger.error("[VideoGenerator::Planner] Raw response (first 500 chars): #{text&.first(500)}")
      raise "Failed to parse AI video plan: #{e.message}"
    end
  end
end
