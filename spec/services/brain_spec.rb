# Verifies customer drafting, confidence handling, booking context, and provider selection.
require "rails_helper"

RSpec.describe Brain do
  let(:business) { create(:business) }
  let(:conversation) { create(:conversation, business: business) }
  let(:message) { create(:message, conversation: conversation) }

  let(:mock_provider) { instance_double(AI::Provider) }
  let(:brain) { Brain.new(provider: mock_provider) }

  let(:ai_response) do
    AI::Response.new(
      text: "Yes, we offer gel manicures for $35!",
      model: "claude-sonnet-4-5-20250514",
      latency_ms: 800,
      input_tokens: 300,
      output_tokens: 40,
      cost_cents: 0.015
    )
  end

  describe "#handle_inbound" do
    before do
      allow(mock_provider).to receive(:draft).and_return(ai_response)
    end

    it "calls the AI provider with system and user prompts" do
      brain.handle_inbound(message)

      expect(mock_provider).to have_received(:draft).with(
        prompt: a_string_including(message.content),
        system: a_string_including(business.name).and(a_string_including(business.knowledge_base))
      )
    end

    it "saves the AI draft on the message" do
      brain.handle_inbound(message)
      message.reload

      expect(message.ai_draft).to eq("Yes, we offer gel manicures for $35!")
      expect(message.ai_provider).to eq("claude-sonnet-4-5-20250514")
      expect(message.ai_latency_ms).to eq(800)
      expect(message.status).to eq("pending_approval")
    end

    it "sets high confidence when AI doesn't hedge" do
      brain.handle_inbound(message)
      message.reload

      expect(message.confidence_score).to eq(0.7)
    end

    it "sets low confidence when AI hedges" do
      hedging_response = AI::Response.new(
        text: "I'm not sure about that, you may want to call the store.",
        model: "claude-sonnet-4-5-20250514",
        latency_ms: 600,
        input_tokens: 300,
        output_tokens: 30,
        cost_cents: 0.012
      )
      allow(mock_provider).to receive(:draft).and_return(hedging_response)

      brain.handle_inbound(message)
      message.reload

      expect(message.confidence_score).to eq(0.3)
    end

    it "downgrades confidence when draft contains prices not in the KB" do
      hallucinated_response = AI::Response.new(
        text: "Yes, we sell full size mattresses starting at $399!\n[CONFIDENCE: HIGH]",
        model: "gemini-2.0-flash-lite",
        latency_ms: 400,
        input_tokens: 200,
        output_tokens: 20,
        cost_cents: 0.005
      )
      allow(mock_provider).to receive(:draft).and_return(hallucinated_response)

      brain.handle_inbound(message)
      message.reload

      expect(message.confidence_score).to eq(0.3)
    end

    it "keeps confidence when draft prices match the KB" do
      grounded_response = AI::Response.new(
        text: "Yes, gel manicures are $35!\n[CONFIDENCE: HIGH]",
        model: "gemini-2.0-flash-lite",
        latency_ms: 400,
        input_tokens: 200,
        output_tokens: 20,
        cost_cents: 0.005
      )
      allow(mock_provider).to receive(:draft).and_return(grounded_response)

      brain.handle_inbound(message)
      message.reload

      expect(message.confidence_score).to eq(0.95)
    end

    it "strips malformed inline confidence tags from visible draft text" do
      malformed_response = AI::Response.new(
        text: "謝謝！ [CONFIDENCE: HIGH]謝謝！",
        model: "gemini-2.0-flash-lite",
        latency_ms: 400,
        input_tokens: 200,
        output_tokens: 20,
        cost_cents: 0.005
      )
      allow(mock_provider).to receive(:draft).and_return(malformed_response)

      brain.handle_inbound(message)
      message.reload

      expect(message.ai_draft).to eq("謝謝！")
      expect(message.ai_draft).not_to include("[CONFIDENCE:")
      expect(message.confidence_score).to eq(0.95)
    end

    it "keeps both sides when malformed inline tag splits different text" do
      malformed_response = AI::Response.new(
        text: "Yes, we can help. [CONFIDENCE: MEDIUM] Please call us first.",
        model: "gemini-2.0-flash-lite",
        latency_ms: 400,
        input_tokens: 200,
        output_tokens: 20,
        cost_cents: 0.005
      )
      allow(mock_provider).to receive(:draft).and_return(malformed_response)

      brain.handle_inbound(message)
      message.reload

      expect(message.ai_draft).to eq("Yes, we can help. Please call us first.")
      expect(message.confidence_score).to eq(0.7)
    end

    it "includes anti-extrapolation rules in the system prompt" do
      brain.handle_inbound(message)

      expect(mock_provider).to have_received(:draft).with(
        prompt: anything,
        system: a_string_including("NEVER make up facts. Only use info from above")
      )
    end

    it "includes conversation history in the prompt" do
      create(:message, conversation: conversation, content: "Hi there", created_at: 1.minute.ago)

      brain.handle_inbound(message)

      expect(mock_provider).to have_received(:draft).with(
        prompt: a_string_including("Hi there"),
        system: anything
      )
    end
  end

  describe "provider routing" do
    before do
      allow(mock_provider).to receive(:draft).and_return(ai_response)
    end

    %w[facebook instagram].each do |platform|
      it "uses the DM factory for #{platform} when no provider is supplied" do
        conversation.update!(platform: platform)
        expect(AI::ProviderFactory).to receive(:dm_provider).and_return(mock_provider)
        expect(AI::ProviderFactory).not_to receive(:default_provider)

        Brain.new.handle_inbound(message)
        expect(message.reload.ai_draft).to eq(ai_response.text)
      end
    end

    [ ["google", :direct_message], ["facebook", :comment] ].each do |platform, type|
      it "uses the default factory for #{platform} #{type} when no provider is supplied" do
        conversation.update!(platform: platform, conversation_type: type)
        expect(AI::ProviderFactory).to receive(:default_provider).and_return(mock_provider)
        expect(AI::ProviderFactory).not_to receive(:dm_provider)

        Brain.new.handle_inbound(message)
        expect(message.reload.ai_draft).to eq(ai_response.text)
      end
    end

    it "uses the default factory for a DM revision when no provider is supplied" do
      expect(AI::ProviderFactory).to receive(:default_provider).and_return(mock_provider)
      expect(AI::ProviderFactory).not_to receive(:dm_provider)

      Brain.new.revise_draft(message)
      expect(message.reload.ai_draft).to eq(ai_response.text)
    end

    it "uses an explicit provider for Instagram DMs without consulting factories" do
      conversation.update!(platform: "instagram")
      expect(AI::ProviderFactory).not_to receive(:default_provider)
      expect(AI::ProviderFactory).not_to receive(:dm_provider)

      brain.handle_inbound(message)
      expect(message.reload.ai_draft).to eq(ai_response.text)
    end

    it "uses an explicit provider for revisions without consulting factories" do
      expect(AI::ProviderFactory).not_to receive(:default_provider)
      expect(AI::ProviderFactory).not_to receive(:dm_provider)

      brain.revise_draft(message)
      expect(message.reload.ai_draft).to eq(ai_response.text)
    end
  end

  describe "booking tool calls" do
    let!(:resource) { create(:bookable_resource, :nail_tech, business: business) }
    let(:mock_provider) { AI::Providers::MockProvider.new }
    let(:brain_instance) { Brain.new(provider: mock_provider) }

    before do
      # Stub BookingIntentParser to avoid real API calls during system prompt build
      allow_any_instance_of(BookingIntentParser).to receive(:parse).and_return(nil)
    end

    it "stores booking_params via tool call during handle_inbound" do
      message.update!(content: "I'm Jane. Book April 15 at 2pm; call me at 510-555-1234.")
      # Stub the provider to return a tool call then a final text response
      mock_provider.stub_tool_calls([
        { id: "call_1", name: "manage_booking", arguments: {
          "action" => "book", "customer" => "Jane", "date" => "2026-04-15",
          "start" => "14:00", "resource" => "Tammy", "notes" => "Manicure",
          "contact" => "510-555-1234"
        } }
      ])
      # After tool execution, provider returns the final text
      mock_provider.stub_next("Booked! Jane at 2:00 PM with Tammy.\n[CONFIDENCE: HIGH]")

      brain_instance.handle_inbound(message)
      message.reload

      expect(message.booking_params).to be_a(Array)
      expect(message.booking_params.first["action"]).to eq("book")
      expect(message.booking_params.first["resource"]).to eq("Tammy")
      expect(message.booking_params.first["customer"]).to eq("Jane")
      expect(message.booking_params.first["contact"]).to eq("510-555-1234")
      expect(message.ai_draft).to eq("Booked! Jane at 2:00 PM with Tammy.")
    end

    it "returns INVALID_CONTACT and stages nothing when the model copies a KB-only phone" do
      business.update!(knowledge_base: "Business phone: 202-555-0123")
      provider_args = { "action" => "book", "customer" => "Jane", "date" => "2026-04-15", "start" => "14:00", "contact" => "202-555-0123" }
      mock_provider.stub_tool_calls([{ id: "bad_contact", name: "manage_booking", arguments: provider_args }])
      mock_provider.stub_next("What number should I use? [CONFIDENCE: HIGH]")
      allow(mock_provider).to receive(:chat).and_wrap_original do |original, **kwargs|
        if kwargs[:messages].last[:role] == "tool"
          expect(kwargs[:messages].last[:content]).to start_with("INVALID_CONTACT:")
        end
        original.call(**kwargs)
      end

      brain_instance.handle_inbound(message)

      expect(message.reload.booking_params).to be_nil
      expect(mock_provider).to have_received(:chat).twice
    end

    it "allows a retry without optional contact after INVALID_CONTACT" do
      calls = ["202-555-0123", nil].map do |contact|
        AI::Response.new(text: "", model: "mock-v1", latency_ms: 0, input_tokens: 0, output_tokens: 0, cost_cents: 0,
          tool_calls: [{ id: SecureRandom.uuid, name: "manage_booking", arguments: {
            "action" => "book", "customer" => "Jane", "date" => "2026-04-15", "start" => "14:00", "contact" => contact
          } }])
      end
      final = AI::Response.new(text: "Booked. [CONFIDENCE: HIGH]", model: "mock-v1", latency_ms: 0, input_tokens: 0, output_tokens: 0, cost_cents: 0)
      allow(mock_provider).to receive(:chat).and_return(*calls, final)

      brain_instance.handle_inbound(message)

      expect(message.reload.booking_params.size).to eq(1)
      expect(message.booking_params.first["contact"]).to be_nil
    end

    it "detects conflicts via DB check and returns conflict info" do
      zone = business.time_zone_object
      create(:booking, business: business, bookable_resource: resource,
             customer_name: "Existing", starts_at: zone.parse("2026-04-15 14:00"),
             ends_at: zone.parse("2026-04-15 15:00"))

      result = brain_instance.send(:booking_tool_book, business, {
        "customer" => "Jane", "date" => "2026-04-15",
        "start" => "14:00", "resource" => "Tammy"
      })

      expect(result).to include("CONFLICT")
    end

    it "uses 1-shot draft for non-booking businesses" do
      # Use a conversation on a business with no bookable resources
      no_booking_biz = create(:business)
      no_booking_conv = create(:conversation, business: no_booking_biz)
      no_booking_msg = create(:message, conversation: no_booking_conv)

      mock_provider.stub_next("We're open until 5pm.\n[CONFIDENCE: HIGH]")

      brain_instance.handle_inbound(no_booking_msg)
      no_booking_msg.reload

      expect(no_booking_msg.ai_draft).to eq("We're open until 5pm.")
      expect(no_booking_msg.booking_params).to be_nil
    end
  end

  describe "booking schedule block" do
    let(:brain_instance) { Brain.new(provider: mock_provider) }

    it "returns empty string when business has no resources" do
      result = brain_instance.send(:booking_schedule_block, business)
      expect(result).to eq("")
    end

    it "includes schedule when business has active resources" do
      resource = create(:bookable_resource, :nail_tech, business: business)
      local_time = Time.current.in_time_zone(business.time_zone_object)
      create(:booking, business: business, bookable_resource: resource,
                       customer_name: "Jane", notes: "Manicure",
                       starts_at: local_time.change(hour: 14, min: 0),
                       ends_at: local_time.change(hour: 15, min: 0))

      result = brain_instance.send(:booking_schedule_block, business)
      expect(result).to include("Booking Schedule")
      expect(result).to include("Tammy")
      expect(result).to include("Jane")
    end

    it "returns empty string when all resources are voided" do
      create(:bookable_resource, :nail_tech, business: business, active: false)
      result = brain_instance.send(:booking_schedule_block, business)
      expect(result).to eq("")
    end
  end

  describe ".default_provider" do
    it "uses the default Flash Lite model when Gemini key is set" do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return("test-key")
      allow(ENV).to receive(:fetch).with("GEMINI_API_KEY").and_return("test-key")

      provider = Brain.default_provider
      expect(provider).to be_a(AI::Providers::GeminiProvider)
      expect(provider.model).to eq("gemini-3.5-flash-lite")
    end

    it "falls back to Claude when only Anthropic key is set" do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return(nil)
      allow(ENV).to receive(:[]).with("ANTHROPIC_API_KEY").and_return("test-key")
      allow(ENV).to receive(:fetch).with("ANTHROPIC_API_KEY").and_return("test-key")

      provider = Brain.default_provider
      expect(provider).to be_a(AI::Providers::ClaudeProvider)
    end

    it "falls back to mock provider when no API keys set" do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return(nil)
      allow(ENV).to receive(:[]).with("ANTHROPIC_API_KEY").and_return(nil)

      provider = Brain.default_provider
      expect(provider).to be_a(AI::Providers::MockProvider)
    end
  end

  describe "booking rules block" do
    let(:brain_instance) { Brain.new(provider: mock_provider) }

    it "returns empty string when business has no resources" do
      result = brain_instance.send(:booking_rules_block, business)
      expect(result).to eq("")
    end

    it "includes booking rules when business has active resources" do
      create(:bookable_resource, :nail_tech, business: business)
      result = brain_instance.send(:booking_rules_block, business)
      expect(result).to include("manage_booking")
      expect(result).to include("reschedule")
    end
  end
end
