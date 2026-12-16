# Central registry of AI model metadata — pricing, token budgets, and
# capabilities. Providers and services both reference this instead of
# maintaining their own copies.
#
# Token budgets for thinking models (Gemini Pro/Flash, Claude with extended
# thinking) are set higher because internal reasoning counts against
# the provider's output limit. Services should avoid unnecessarily low limits.
module AI
  module ModelConfig
    GEMINI_DEFAULT_MODEL = "gemini-3.5-flash-lite"
    GEMINI_DM_MODEL = "gemini-3.8-flash"
    GEMINI_FAST_MODEL = "gemini-3.5-flash-lite"
    GEMINI_AUDIO_MODEL = "gemini-3.8-flash"

    MODELS = {
      # Gemini models
      "gemini-3.5-flash-lite" => { input_cents_per_m: 30, output_cents_per_m: 250, draft_tokens: 4000, chat_tokens: 8000, thinking: true, thinking_level: "minimal" },
      # Standard rates from Jan 1, 2027; .for applies the 2026 introductory rates.
      "gemini-3.8-flash" => { input_cents_per_m: 150, output_cents_per_m: 750, draft_tokens: 8000, chat_tokens: 16_000, thinking: true, thinking_level: "medium" },
      # Historical model rates remain available for recorded usage diagnostics.
      "gemini-2.5-flash-lite" => { input_cents_per_m: 10,   output_cents_per_m: 40,   draft_tokens: 1000, chat_tokens: 2000, thinking: false },
      "gemini-2.5-flash"      => { input_cents_per_m: 30,   output_cents_per_m: 250,  draft_tokens: 4000, chat_tokens: 8000, thinking: true },
      "gemini-2.5-pro"        => { input_cents_per_m: 125,  output_cents_per_m: 1000, draft_tokens: 4000, chat_tokens: 8000, thinking: true },

      # Claude models
      "claude-sonnet-4-5-20250514" => { input_cents_per_m: 300, output_cents_per_m: 1500, draft_tokens: 1000, chat_tokens: 2000, thinking: false }
    }.freeze

    # Look up config for a model, falling back to safe defaults for unknown models.
    def self.for(model_id, at: Date.current)
      config = MODELS.fetch(model_id) do
        { input_cents_per_m: 100, output_cents_per_m: 500, draft_tokens: 2000, chat_tokens: 4000, thinking: false }
      end

      # Google's published introductory prices expire at the end of 2026.
      if model_id == GEMINI_DM_MODEL && at < Date.new(2027, 1, 1)
        config.merge(input_cents_per_m: 75, output_cents_per_m: 375)
      else
        config
      end
    end
  end
end
