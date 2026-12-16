# Merges new information into an existing knowledge base using AI.
# Shared by ApplyKbSuggestionJob (single-fact corrections) and
# OnboardingAgentService (conversation-extracted updates).
# Always preserves existing KB content — only adds, replaces, or corrects.
class KbMerger
  MERGE_SYSTEM = <<~SYSTEM.freeze
    You are editing a business knowledge base. New information needs to
    be incorporated. Your job is to update the knowledge base so the new
    information replaces or supplements the old information seamlessly.

    Rules:
    - If the new info DIRECTLY contradicts an existing fact, REPLACE that fact. For example, if KB says "open 9-5" and new info says "open 9-6", change it to "open 9-6".
    - If the new info NEGATES an existing fact (e.g. "no longer sells X", "does not offer Y"), REMOVE the old fact entirely. Do NOT keep both the old claim and the negation.
    - If the new info adds something not in the KB, ADD it in the most logical section.
    - If existing info and the new info are about the same topic but different specifics (e.g. hours for different days), MERGE them — keep both.
    - Do NOT touch existing facts that are unrelated to the new info.
    - Preserve the existing format, structure, and tone exactly.
    - Output ONLY the complete updated knowledge base. No explanations, no commentary.
  SYSTEM

  # Merges +new_info+ into +existing_kb+ for +business+.
  # Returns the merged KB string. Falls back to appending if the AI
  # output is suspiciously short (likely truncated/hallucinated).
  def self.merge(existing_kb, new_info, business:, caller_tag: "kb_merger")
    provider = Brain.default_provider

    prompt = <<~PROMPT
      Current knowledge base:
      #{existing_kb}

      New information to incorporate:
      #{new_info}

      Output the updated knowledge base:
    PROMPT

    response = provider.draft(prompt: prompt, system: MERGE_SYSTEM, max_tokens: 32_000)
    AI::UsageLogger.log(business: business, caller: caller_tag, response: response)

    result = response.text.strip

    if result.length < existing_kb.length * 0.8
      Rails.logger.warn "[#{caller_tag}] AI output too short (#{result.length} vs #{existing_kb.length}), falling back to append"
      return "#{existing_kb}\n\n#{new_info}"
    end

    result
  end
end
