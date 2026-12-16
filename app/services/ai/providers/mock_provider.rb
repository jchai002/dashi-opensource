# Fake AI provider for development and testing. Returns a canned response
# so you can test the full pipeline without burning API credits.
module AI
  module Providers
    class MockProvider < Provider
      ONBOARDING_RESPONSES = [
        "Welcome! I'm Dashi, and I'll help you set up your business profile. Let's start with the basics — what's the name of your business?",
        "Great! And what type of business is it? For example: restaurant, nail salon, barbershop, retail store, etc.",
        "What are your hours of operation? For example: Mon-Fri 9am-6pm, Sat 10am-4pm.",
        "Where is your business located? Please share your full address.",
        "What services or products do you offer? Feel free to list your main ones.",
        "Is there anything else customers should know about your business? Any specialties, languages spoken, or common questions you get?",
        "Wonderful! I think I have a good picture of your business now. Take a look at the knowledge base on the right — feel free to click \"I'm done\" when you're satisfied!"
      ].freeze

      def draft(prompt:, system:, max_tokens: nil, images: nil)
        Rails.logger.info "[MockProvider] System: #{system[0..100]}..."
        Rails.logger.info "[MockProvider] Prompt: #{prompt}"

        return next_text_response(prompt.length) if @next_text

        AI::Response.new(
          text: "Thank you for reaching out! We'd be happy to help. Please let us know if you have any specific questions about our services or hours.",
          model: "mock-v1",
          latency_ms: 50,
          input_tokens: prompt.length,
          output_tokens: 30,
          cost_cents: 0.0
        )
      end
      # Multi-turn — returns the next canned onboarding response based on
      # how many assistant messages have been sent so far.
      # Supports tool calling: if next_tool_calls is set, returns those instead.
      def chat(messages:, system:, max_tokens: nil, tools: nil)
        # Allow tests to inject tool call responses
        if @next_tool_calls
          tc = @next_tool_calls
          @next_tool_calls = nil
          return AI::Response.new(
            text: "", model: "mock-v1", latency_ms: 50,
            input_tokens: 0, output_tokens: 0, cost_cents: 0.0,
            tool_calls: tc, finish_reason: "tool_use"
          )
        end

        input_tokens = messages.sum { |m| m[:content].to_s.length }
        return next_text_response(input_tokens) if @next_text

        assistant_count = messages.count { |m| m[:role] == "assistant" }
        text = ONBOARDING_RESPONSES[assistant_count] || ONBOARDING_RESPONSES.last

        Rails.logger.info "[MockProvider] Chat turn #{assistant_count + 1}: #{text[0..80]}..."

        AI::Response.new(
          text: text,
          model: "mock-v1",
          latency_ms: 50,
          input_tokens: input_tokens,
          output_tokens: text.length,
          cost_cents: 0.0
        )
      end

      # Allows tests to pre-load tool calls for the next chat() invocation.
      def stub_tool_calls(tool_calls)
        @next_tool_calls = tool_calls
      end

      # Queues a specific text response for the next draft() or chat() call
      # (after tool calls are exhausted). Useful for chaining: stub_tool_calls
      # then stub_next for the final text.
      def stub_next(text)
        @next_text = text
      end

      private

      def next_text_response(input_tokens)
        text = @next_text || "Thank you for reaching out! We'd be happy to help."
        @next_text = nil
        AI::Response.new(
          text: text, model: "mock-v1", latency_ms: 50,
          input_tokens: input_tokens, output_tokens: text.length, cost_cents: 0.0
        )
      end
    end
  end
end
