# Centralized AI provider selection. Picks the best available provider
# based on which API keys are configured. All services that need an AI
# provider should go through this factory instead of duplicating the
# ENV-checking logic.
#
# Text tiers plus dedicated audio perception:
#   - dm_provider: high-quality model for customer DM drafts (Flash)
#   - default_provider: general-purpose model for drafting (Flash Lite)
#   - fast_provider: lightweight model for classification/extraction (Flash Lite)
#   - audio_provider: stronger perception without a lower-quality audio fallback
module AI
  class ProviderFactory
    # Live needs real, restricted Google credentials; never return a text/mock fallback.
    def self.live_provider
      AI::Providers::GeminiLiveProvider.new
    end

    # High-quality provider for customer-facing DM drafts.
    # Uses the stronger Flash model for tone and instruction following.
    def self.dm_provider
      model = AI::ModelConfig::GEMINI_DM_MODEL
      build(model, fallback_model: fallback_model_for(model))
    end

    # General-purpose provider for drafting and reasoning tasks.
    # Used for reviews, comments, content adaptation, etc.
    def self.default_provider(model: AI::ModelConfig::GEMINI_DEFAULT_MODEL)
      build(model, fallback_model: fallback_model_for(model))
    end

    # Cheap/fast provider for classification and structured extraction.
    # Flash Lite uses minimal thinking unless a call includes tools.
    def self.fast_provider
      build(AI::ModelConfig::GEMINI_FAST_MODEL)
    end

    # Audio classification needs stronger perception. Do not silently fall
    # back to Flash Lite, which misclassified synthetic tones in live checks.
    def self.audio_provider
      build(AI::ModelConfig::GEMINI_AUDIO_MODEL)
    end

    def self.build(model, fallback_model: nil)
      if ENV["GEMINI_API_KEY"].present?
        AI::Providers::GeminiProvider.new(model: model, fallback_model: fallback_model)
      elsif ENV["ANTHROPIC_API_KEY"].present?
        AI::Providers::ClaudeProvider.new
      else
        AI::Providers::MockProvider.new
      end
    end
    private_class_method :build

    def self.fallback_model_for(model)
      AI::Providers::GeminiProvider.fallback_model_for(model)
    end
    private_class_method :fallback_model_for
  end
end
