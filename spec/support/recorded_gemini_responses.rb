# Reuses historical generateContent answers at the provider interface for
# workflow regression tests. These are not Interactions API recordings or
# evidence of current model quality; wire compatibility has separate specs.
module RecordedGeminiResponses
  def replay_gemini_response(cassette_name)
    cassette = YAML.safe_load_file(Rails.root.join("spec/cassettes", "#{cassette_name}.yml"))
    responses = cassette.fetch("http_interactions").map do |interaction|
      raise "Expected a successful recorded Gemini response" unless interaction.dig("response", "status", "code") == 200

      data = JSON.parse(interaction.dig("response", "body", "string"))
      parts = data.dig("candidates", 0, "content", "parts") || []
      raise "Tool recordings need explicit replay coverage" if parts.any? { |part| part.key?("functionCall") }

      usage = data["usageMetadata"] || {}
      recorded_model = URI(interaction.dig("request", "uri")).path.match(%r{/models/([^/]+):generateContent\z})[1]
      AI::Response.new(text: parts.reject { |part| part["thought"] }.map { |part| part["text"] }.join,
        model: recorded_model, latency_ms: 0, input_tokens: usage["promptTokenCount"] || 0,
        output_tokens: (usage["candidatesTokenCount"] || 0) + (usage["thoughtsTokenCount"] || 0),
        cost_cents: 0, finish_reason: data.dig("candidates", 0, "finishReason"))
    end

    RSpec::Mocks.with_temporary_scope do
      provider = instance_double(AI::Provider)
      consume = ->(*) { responses.shift || raise("Unexpected additional AI call in #{cassette_name}") }
      allow(provider).to receive(:draft, &consume)
      allow(provider).to receive(:chat, &consume)
      allow(provider).to receive(:json_draft, &consume)
      %i[default_provider dm_provider fast_provider].each do |method|
        allow(AI::ProviderFactory).to receive(method).and_return(provider)
      end
      yield
    end
  end
end

RSpec.configure do |config|
  config.include RecordedGeminiResponses, integration: true
end
