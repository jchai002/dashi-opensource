# Value object returned by every AI provider. Wraps the generated text
# plus usage metrics (tokens, latency, cost) that get stored on the message.
# When the provider supports tool calling, tool_calls contains an array of
# {id:, name:, arguments:} hashes and finish_reason is "tool_use" / "TOOL_CALL".
# provider_content holds opaque native content for adapters that must replay
# signed model turns; business services should continue using text/tool_calls.
module AI
  class Response
    attr_accessor :text, :model, :latency_ms, :input_tokens, :output_tokens,
                  :cost_cents, :tool_calls, :finish_reason, :provider_content

    def initialize(text:, model:, latency_ms:, input_tokens:, output_tokens:,
                   cost_cents:, tool_calls: nil, finish_reason: nil, provider_content: nil)
      @text = text
      @model = model
      @latency_ms = latency_ms
      @input_tokens = input_tokens
      @output_tokens = output_tokens
      @cost_cents = cost_cents
      @tool_calls = tool_calls
      @finish_reason = finish_reason
      @provider_content = provider_content
    end

    def tool_use?
      tool_calls.present?
    end
  end
end
