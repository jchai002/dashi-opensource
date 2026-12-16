# Translates and reformats parsed content for a specific Western platform.
# Takes structured content (title, body, hashtags) from the Parser output,
# plus the business's knowledge base for brand/tone consistency, and calls
# the AI provider to produce platform-appropriate adapted text.
#
# Pure service — no DB writes. The calling job (AdaptContentJob) handles
# persistence. Each target platform gets a different prompt style:
#   - Facebook: longer narrative, business-oriented hashtags
#   - Instagram: concise visual caption, trending hashtags
#   - TikTok: short punchy caption, heavy hashtag use
module ContentBridge
  class Adapter
    Result = Struct.new(:post_body, :hashtags, :title, :ai_response, keyword_init: true)

    def initialize(provider: Brain.default_provider)
      @provider = provider
    end

    # Adapts parsed content for a target platform.
    #
    # @param parsed_content [Hash] from CrossPost#parsed_content
    # @param target_platform [String] "facebook", "instagram", or "tiktok"
    # @param business [Business] for KB context and brand tone
    # @return [ContentBridge::Adapter::Result]
    def adapt(parsed_content, target_platform:, business:)
      system = build_system_prompt(target_platform, business)
      prompt = build_user_prompt(parsed_content)

      response = @provider.draft(prompt: prompt, system: system)
      parsed = extract_json(response.text)

      Result.new(
        post_body: parsed["text"] || "",
        hashtags: Array(parsed["hashtags"]),
        title: parsed["title"],
        ai_response: response
      )
    end

    private

    def build_system_prompt(target_platform, business)
      <<~SYSTEM
        You are a social media content adapter. You translate and reformat content
        for posting on #{target_platform.capitalize}.

        #{platform_guidelines(target_platform)}

        Business context (use for tone and brand voice):
        #{business.knowledge_base.presence || "No specific brand guidelines available."}

        Rules:
        - Faithfully translate the content to English — this is a TRANSLATION, not a rewrite
        - Preserve ALL specific product details, features, specs, prices, measurements,
          materials, warranties, and selling points from the original. Do not summarize
          or generalize — if the original lists 5 features, list all 5
        - Do NOT add any information that is not in the original post. Do not pull in
          store hours, addresses, or other details from the business context — only use
          the business context for tone and brand voice
        - Do NOT add introductory filler, generic greetings, or padding sentences that
          weren't in the original (e.g. "We know choosing X can be tough...")
        - Match the original's tone and energy — if the original is casual and direct,
          keep it casual and direct. Do not make it sound like a corporate brochure
        - Adapt the format (length, hashtag style) for #{target_platform.capitalize}'s
          audience, but the substance and tone must match the original
        - Return ONLY valid JSON with these fields:
          - "text" (string): the adapted post text, ready to paste
          - "hashtags" (array of strings): platform-appropriate hashtags without # prefix
          #{title_instruction(target_platform)}
        - Return ONLY the JSON object, no markdown fences, no explanation
      SYSTEM
    end

    def platform_guidelines(platform)
      case platform
      when "facebook"
        "Facebook guidelines:\n" \
        "- Longer narrative style, 2-4 paragraphs OK\n" \
        "- Conversational and engaging tone\n" \
        "- 3-5 relevant hashtags at the end\n" \
        "- Include a call to action when appropriate"
      when "instagram"
        "Instagram guidelines:\n" \
        "- Concise, visual-first caption\n" \
        "- Use line breaks for readability\n" \
        "- 10-15 relevant hashtags mixing popular and niche\n" \
        "- Emoji use is welcome"
      when "tiktok"
        "TikTok guidelines:\n" \
        "- Very short, punchy caption (1-2 sentences max)\n" \
        "- Hook the viewer immediately\n" \
        "- 5-8 trending and niche hashtags\n" \
        "- Casual, Gen-Z friendly tone"
      else
        "Adapt the content appropriately for the target platform."
      end
    end

    # Translate the title if the original content has one. For video posts
    # Facebook uses it as the dedicated Reel title; everything else gets it
    # prepended to the body by the UI layer.
    def title_instruction(_platform)
      '- "title" (string): translate the original title to English. Keep it short (max 100 chars). Must not be null or empty.'
    end

    def build_user_prompt(parsed_content)
      parts = []
      parts << "Content type: #{parsed_content['note_type']}" if parsed_content["note_type"].present?
      parts << "Title: #{parsed_content['title']}" if parsed_content["title"].present?
      parts << "Body:\n#{parsed_content['body']}" if parsed_content["body"].present?
      parts << "Original hashtags: #{parsed_content['hashtags'].join(', ')}" if parsed_content["hashtags"].present?
      parts << "Author: #{parsed_content['author']}" if parsed_content["author"].present?
      parts.join("\n\n")
    end

    def extract_json(text)
      cleaned = text.strip
      cleaned = cleaned.sub(/\A```(?:json)?\s*\n?/, "").sub(/\n?\s*```\z/, "")
      JSON.parse(cleaned)
    rescue JSON::ParserError => e
      Rails.logger.error("[ContentBridge::Adapter] Failed to parse AI response as JSON: #{e.message}")
      {}
    end
  end
end
