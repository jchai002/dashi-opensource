# Verifies the Interactions wire contract and tool replay without calling Google.
require "rails_helper"

RSpec.describe AI::Providers::GeminiProvider do
  let(:provider) { described_class.new }
  let(:endpoint) { "https://generativelanguage.googleapis.com/v1beta/interactions" }
  let(:tools) do
    [ { name: "check_availability", description: "Check a slot", parameters: {
      time: { type: "string", required: true, enum: [ "AM", "PM" ] }
    } } ]
  end

  before do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with("GEMINI_API_KEY").and_return("test-key")
  end

  it "uses header authentication, a pinned revision, and stateless requests" do
    stub_request(:post, endpoint).with(headers: {
      "X-Goog-Api-Key" => "test-key", "Api-Revision" => "2026-05-20", "Content-Type" => "application/json"
    }).with do |request|
      expect(JSON.parse(request.body)).to eq(
        "model" => "gemini-3.5-flash-lite", "store" => false, "system_instruction" => "Use the KB",
        "input" => [ { "type" => "user_input", "content" => [ { "type" => "text", "text" => "How much?" } ] } ],
        "generation_config" => { "max_output_tokens" => 4000, "thinking_level" => "minimal" }
      )
      true
    end.to_return(status: 200, body: text_response("A pedicure is $30."))

    response = provider.draft(prompt: "How much?", system: "Use the KB")

    expect(response.text).to eq("A pedicure is $30.")
    expect(response.finish_reason).to eq("completed")
    expect(response.model).to eq("gemini-3.5-flash-lite")
  end

  it "maps image, PDF, audio, and video inputs to their explicit content types" do
    media = [ "image/jpeg", "application/pdf", "audio/mpeg", "video/mp4" ].map { |mime| { mime_type: mime, data: "base64-fixture" } }
    stub_request(:post, endpoint).with do |request|
      content = JSON.parse(request.body).fetch("input").first.fetch("content")
      expect(content.drop(1)).to eq(media.zip(%w[image document audio video]).map { |item, type|
        { "type" => type, "mime_type" => item[:mime_type], "data" => "base64-fixture" }
      })
      true
    end.to_return(status: 200, body: text_response("analysis"))

    expect(provider.draft(prompt: "Analyze", system: "Analyze media", images: media).text).to eq("analysis")
  end

  it "normalizes nested JSON schema types without changing enum values or property names" do
    schema = { type: "OBJECT", properties: { type: { type: "STRING", enum: [ "AM", "PM" ] },
      items: { type: "ARRAY", items: { type: "INTEGER" } } }, required: [ "type" ] }
    stub_request(:post, endpoint).with do |request|
      body = JSON.parse(request.body)
      expect(body.fetch("response_format")).to eq(
        "type" => "text", "mime_type" => "application/json", "schema" => {
          "type" => "object", "properties" => { "type" => { "type" => "string", "enum" => [ "AM", "PM" ] },
            "items" => { "type" => "array", "items" => { "type" => "integer" } } }, "required" => [ "type" ]
        }
      )
      expect(body.fetch("generation_config").fetch("max_output_tokens")).to eq(123)
      true
    end.to_return(status: 200, body: text_response('{"type":"AM"}'))

    expect(provider.json_draft(prompt: "Return JSON", system: "JSON", schema: schema, max_tokens: 123).text).to eq('{"type":"AM"}')
  end

  it "supports JSON mode without a schema" do
    stub_request(:post, endpoint).with(body: hash_including(
      "response_format" => { "type" => "text", "mime_type" => "application/json" }
    )).to_return(status: 200, body: text_response("{}"))

    expect(provider.json_draft(prompt: "JSON", system: "JSON").text).to eq("{}")
  end

  it "normalizes the WAV MIME alias used by Active Storage" do
    stub_request(:post, endpoint).with do |request|
      audio = JSON.parse(request.body).fetch("input").first.fetch("content").last
      expect(audio).to eq("type" => "audio", "mime_type" => "audio/wav", "data" => "synthetic-wav")
      true
    end.to_return(status: 200, body: text_response("A steady tone."))

    provider.draft(prompt: "Classify", system: "Analyze", images: [ { mime_type: "audio/x-wav", data: "synthetic-wav" } ])
  end

  it "maps custom text history to user_input and model_output steps" do
    stub_request(:post, endpoint).with do |request|
      expect(JSON.parse(request.body).fetch("input")).to eq([
        { "type" => "user_input", "content" => [ { "type" => "text", "text" => "Hello" } ] },
        { "type" => "model_output", "content" => [ { "type" => "text", "text" => "Hi" } ] },
        { "type" => "user_input", "content" => [ { "type" => "text", "text" => "How much?" } ] }
      ])
      true
    end.to_return(status: 200, body: text_response("$30"))

    provider.chat(messages: [ { role: "user", content: "Hello" }, { role: "assistant", content: "Hi" },
      { role: "user", content: "How much?" } ], system: "Use KB")
  end

  it "offers function schemas and medium thinking for tool use" do
    stub_request(:post, endpoint).with do |request|
      body = JSON.parse(request.body)
      expect(body.fetch("tools")).to eq([
        { "type" => "function", "name" => "check_availability", "description" => "Check a slot",
          "parameters" => { "type" => "object", "properties" => { "time" => { "type" => "string", "enum" => [ "AM", "PM" ] } },
            "required" => [ "time" ] } }
      ])
      expect(body.fetch("generation_config")).to eq("max_output_tokens" => 8000, "thinking_level" => "medium")
      true
    end.to_return(status: 200, body: text_response("No tool needed"))

    provider.chat(messages: [ { role: "user", content: "Hi" } ], system: "Help", tools: tools)
  end

  it "keeps minimal thinking and a small output cap for fast classification" do
    stub_request(:post, endpoint).with(body: hash_including(
      "generation_config" => { "max_output_tokens" => 20, "thinking_level" => "minimal" }
    )).to_return(status: 200, body: text_response("APPROVE"))

    expect(provider.draft(prompt: "ok", system: "Classify", max_tokens: 20).text).to eq("APPROVE")
  end

  it "falls back on capacity errors using the fallback model's budget and thinking" do
    stub_model("gemini-3.5-flash-lite").to_return(status: 503, body: "upstream unavailable")
    stub_model("gemini-3.8-flash").with(body: hash_including(
      "generation_config" => { "max_output_tokens" => 8000, "thinking_level" => "medium" }
    )).to_return(status: 200, body: text_response("fallback answer"))

    response = provider.draft(prompt: "Hello", system: "Reply")

    expect(response.text).to eq("fallback answer")
    expect(response.model).to eq("gemini-3.8-flash")
  end

  it "does not fall back on authentication or request errors" do
    stub_model(provider.model).to_return(status: 400, body: { error: { message: "Invalid argument" } }.to_json)

    expect { provider.draft(prompt: "Hi", system: "Reply") }.to raise_error(described_class::ApiError, /400.*Invalid argument/)
    expect(WebMock).not_to have_requested(:post, endpoint).with(body: hash_including("model" => "gemini-3.8-flash"))
  end

  it "replays native thought and function steps exactly through successive tool rounds" do
    first_steps = [ { "type" => "thought", "signature" => "opaque-signature-1", "summary" => [ { "type" => "text", "text" => "Private reasoning" } ] },
      { "type" => "model_output", "content" => [ { "type" => "text", "text" => "I'll check." } ] },
      function_call("call-1", "10:00") ]
    second_steps = [ { "type" => "thought", "signature" => "opaque-signature-2" }, function_call("call-2", "11:00") ]
    requests = []
    replies = [ interaction_response(first_steps, status: "requires_action"), interaction_response(second_steps, status: "requires_action"), text_response("11am is available.") ]
    stub_request(:post, endpoint).to_return do |request|
      requests << JSON.parse(request.body)
      { status: 200, body: replies.shift }
    end
    calls = []
    messages = [ { role: "user", content: "Check 10am then 11am." } ]
    handler = lambda do |name, args|
      calls << [ name, args.dup ]
      args["time"] = "normalized locally"
      calls.size == 1 ? "unavailable" : "available"
    end

    response = provider.chat_with_tools(messages: messages, system: "Check", tools: tools, tool_handler: handler)

    expect(response.text).to eq("11am is available.")
    expect(calls).to eq([ [ "check_availability", { "time" => "10:00" } ], [ "check_availability", { "time" => "11:00" } ] ])
    expect(requests.size).to eq(3)
    expect(requests[2].fetch("input")).to eq([
      { "type" => "user_input", "content" => [ { "type" => "text", "text" => "Check 10am then 11am." } ] },
      *first_steps, function_result("call-1", "unavailable"), *second_steps, function_result("call-2", "available")
    ])
    expect(requests).to all(include("store" => false))
    expect(messages).to eq([ { role: "user", content: "Check 10am then 11am." } ])
  end

  it "matches parallel calls to separate result IDs without losing thought signatures" do
    steps = [ { "type" => "thought", "signature" => "parallel-signature" }, function_call("slot-a", "10:00"), function_call("slot-b", "11:00") ]
    requests = []
    replies = [ interaction_response(steps, status: "requires_action"), text_response("Done") ]
    stub_request(:post, endpoint).to_return do |request|
      requests << JSON.parse(request.body)
      { status: 200, body: replies.shift }
    end

    provider.chat_with_tools(messages: [ { role: "user", content: "Check both" } ], system: "Check", tools: tools,
      tool_handler: ->(_name, args) { args.fetch("time") })

    expect(requests[1].fetch("input").drop(1)).to eq([ *steps, function_result("slot-a", "10:00"), function_result("slot-b", "11:00") ])
  end

  it "excludes thought summaries from visible text and counts billable thought tokens" do
    steps = [ { type: "thought", signature: "signature", summary: [ { type: "text", text: "Private" } ] },
      { type: "model_output", content: [ { type: "text", text: "Answer" } ] } ]
    stub_request(:post, endpoint).to_return(status: 200, body: interaction_response(steps, thought_tokens: 15))

    response = provider.draft(prompt: "Hello", system: "Reply")

    expect(response.text).to eq("Answer")
    expect(response.input_tokens).to eq(10)
    expect(response.output_tokens).to eq(20)
    expect(response.cost_cents).to eq(0.0053)
  end

  it "pins later tool rounds to the model that responded after initial capacity fallback" do
    stub_model(provider.model).to_return(status: 503, body: { error: { message: "Capacity" } }.to_json)
    steps = [ { "type" => "thought", "signature" => "fallback-signature" }, function_call("fallback-call", "10:00") ]
    requests = []
    replies = [ interaction_response(steps, status: "requires_action"), text_response("Done") ]
    stub_model("gemini-3.8-flash").to_return do |request|
      requests << JSON.parse(request.body)
      { status: 200, body: replies.shift }
    end

    response = provider.chat_with_tools(messages: [ { role: "user", content: "Check" } ], system: "Check", tools: tools,
      tool_handler: ->(_name, _args) { "available" })

    expect(response.model).to eq("gemini-3.8-flash")
    expect(WebMock).to have_requested(:post, endpoint).with(body: hash_including("model" => provider.model)).once
    expect(requests.size).to eq(2)
    expect(requests.last.fetch("input").drop(1)).to eq([ *steps, function_result("fallback-call", "available") ])
  end

  it "propagates capacity errors after a tool runs without switching models or repeating actions" do
    stub_model(provider.model).to_return(
      { status: 200, body: interaction_response([ function_call("call-1", "10:00") ], status: "requires_action") },
      { status: 503, body: "Capacity" }
    )
    handler = spy("tool handler", call: "available")

    expect {
      provider.chat_with_tools(messages: [ { role: "user", content: "Check" } ], system: "Check", tools: tools, tool_handler: handler)
    }.to raise_error(described_class::ApiError, /503/)

    expect(handler).to have_received(:call).once
    expect(WebMock).not_to have_requested(:post, endpoint).with(body: hash_including("model" => "gemini-3.8-flash"))
  end

  it "rejects malformed function calls before any tool is executed" do
    stub_request(:post, endpoint).to_return(status: 200, body: interaction_response([
      { type: "function_call", name: "check_availability", arguments: { time: "10:00" } }
    ], status: "requires_action"))
    handler = spy("tool handler")

    expect {
      provider.chat_with_tools(messages: [ { role: "user", content: "Check" } ], system: "Check", tools: tools, tool_handler: handler)
    }.to raise_error(described_class::ApiError, /Invalid.*function call/)
    expect(handler).not_to have_received(:call)
  end

  %w[failed cancelled in_progress requires_continuation].each do |status|
    it "does not treat #{status} interactions as successful answers" do
      stub_request(:post, endpoint).to_return(status: 200, body: interaction_response([], status: status))

      expect { provider.draft(prompt: "Hello", system: "Reply") }.to raise_error(described_class::ApiError, /#{status}/)
    end
  end

  it "retains the truncation signal for content parsers but never executes incomplete tools" do
    stub_request(:post, endpoint).to_return(status: 200, body: interaction_response([], status: "incomplete"))
    expect(provider.draft(prompt: "Hello", system: "Reply").finish_reason).to eq("MAX_TOKENS")

    stub_request(:post, endpoint).to_return(status: 200, body: interaction_response([ function_call("call-1", "10:00") ], status: "incomplete"))
    handler = spy("tool handler")
    expect {
      provider.chat_with_tools(messages: [ { role: "user", content: "Check" } ], system: "Check", tools: tools, tool_handler: handler)
    }.to raise_error(described_class::ApiError, /incomplete.*function call/)
    expect(handler).not_to have_received(:call)
  end

  it "rejects an old-API response rather than silently treating it as an empty answer" do
    stub_request(:post, endpoint).to_return(status: 200, body: { candidates: [] }.to_json)

    expect { provider.draft(prompt: "Hello", system: "Reply") }.to raise_error(described_class::ApiError, /missing status/)
  end

  def stub_model(model)
    stub_request(:post, endpoint).with(body: hash_including("model" => model))
  end

  def text_response(text)
    interaction_response([ { type: "model_output", content: [ { type: "text", text: text } ] } ])
  end

  def interaction_response(steps, status: "completed", thought_tokens: 0)
    { id: "test-interaction", status: status, steps: steps,
      usage: { total_input_tokens: 10, total_output_tokens: 5, total_thought_tokens: thought_tokens } }.to_json
  end

  def function_call(id, time)
    { "type" => "function_call", "id" => id, "name" => "check_availability", "arguments" => { "time" => time } }
  end

  def function_result(id, text)
    { "type" => "function_result", "call_id" => id, "name" => "check_availability", "result" => [ { "type" => "text", "text" => text } ] }
  end
end
