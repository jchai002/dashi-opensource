# Abstract base class for AI providers. Each provider (Claude, Gemini, etc.)
# implements #draft and #chat, returning an AI::Response. Brain and
# OnboardingAgentService call this interface — never a specific provider directly.
# To add a new AI model: subclass this, implement #draft + #chat, drop it in providers/.
#
# Tool calling: pass tools: (array of tool definitions) to #chat. The provider
# maps them to the model's native format. Use #chat_with_tools for automatic
# tool execution loops — it calls #chat, executes tool handlers, appends results,
# and re-invokes until the model stops calling tools.
module AI
  class Provider
    # Application guard against runaway tool loops, cost and latency; not a model limit.
    # Five is a fixed default, not a measured requirement. Each round is one chat()
    # call and can execute multiple tools. On the last round, tools still execute,
    # but their results receive no follow-up model call. Exhaustion marks the trace
    # as an error and returns the last response; it does not raise. Brain retries
    # blank text via DraftResponseJob, but can accept nonblank unfinished text.
    # TODO: Handle exhaustion explicitly before treating the response as complete.
    MAX_TOOL_ROUNDS = 5

    # Single-turn: one user prompt → one response.
    # max_tokens defaults to nil — each provider looks up its model's budget
    # from AI::ModelConfig. Callers should rarely override this.
    # images is an optional array of {data:, mime_type:} hashes for vision models.
    def draft(prompt:, system:, max_tokens: nil, images: nil)
      raise NotImplementedError, "#{self.class}#draft must be implemented"
    end

    # Single-turn structured JSON response. Providers with native JSON mode
    # should override this; the default keeps compatibility for simple providers.
    def json_draft(prompt:, system:, max_tokens: nil, schema: nil, images: nil)
      json_system = "#{system}\n\nReturn only valid JSON. Do not wrap it in markdown."
      draft(prompt: prompt, system: json_system, max_tokens: max_tokens, images: images)
    end

    # Multi-turn conversation. messages is an array of {role:, content:} hashes
    # where role is "user" or "assistant".
    # tools is an optional array of tool definitions (provider maps to native format).
    def chat(messages:, system:, max_tokens: nil, tools: nil)
      raise NotImplementedError, "#{self.class}#chat must be implemented"
    end

    # Orchestrates a multi-turn tool-calling loop:
    # 1. Call chat() with tools
    # 2. If response contains tool_calls, execute each via tool_handler
    # 3. Append tool results to messages, re-invoke chat()
    # 4. Repeat until model returns text (no tool calls) or max rounds reached
    #
    # tool_handler is a callable (proc/lambda/object responding to #call) that
    # receives (tool_name, arguments) and returns a result string.
    def chat_with_tools(messages:, system:, tools:, tool_handler:, max_tokens: nil)
      Telemetry::Tracing.in_span("ai.tool_loop", attributes: { "dashi.ai.max_rounds" => MAX_TOOL_ROUNDS }, record_exception: false) do |span|
        current_messages = messages.dup
        final_response = nil

        MAX_TOOL_ROUNDS.times do |index|
          span.set_attribute("dashi.ai.rounds", index + 1)
          response = chat(messages: current_messages, system: system, max_tokens: max_tokens, tools: tools)
          final_response = response

          break unless response.tool_use?

          # Append the assistant's response (with tool calls) to the conversation
          current_messages << build_assistant_tool_message(response)

          # Trace once where every provider executes its tools; preserve the exact result.
          response.tool_calls.each do |tc|
            result = Telemetry::Tracing.tool_call(tc, round: index + 1) do
              tool_handler.call(tc[:name], tc[:arguments])
            end
            current_messages << build_tool_result_message(tc, result)
          end
        end

        exhausted = final_response&.tool_use? || false
        span.set_attribute("dashi.outcome", exhausted ? "exhausted" : "success")
        span.status = OpenTelemetry::Trace::Status.error("Tool loop round budget exhausted") if exhausted
        final_response
      rescue StandardError => error
        span.set_attribute("error.type", error.class.name)
        span.set_attribute("dashi.outcome", "failed")
        raise
      end
    end

    private

    # Builds a message representing the assistant's tool call request.
    # Subclasses may override for provider-specific formats.
    def build_assistant_tool_message(response)
      { role: "assistant", content: response.text || "",
        tool_calls: response.tool_calls }
    end

    # Builds a message with the tool execution result.
    # Subclasses may override for provider-specific formats.
    def build_tool_result_message(tool_call, result)
      { role: "tool", tool_call_id: tool_call[:id],
        name: tool_call[:name], content: result.to_s }
    end
  end
end
