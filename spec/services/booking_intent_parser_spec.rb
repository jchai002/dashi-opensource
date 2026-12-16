# Verifies booking intent extraction and the fast provider used by the inbox.
require "rails_helper"

RSpec.describe BookingIntentParser do
  let(:business) { create(:business) }
  let!(:resource) { create(:bookable_resource, :nail_tech, business: business) }

  let(:mock_provider) { instance_double(AI::Provider) }
  let(:parser) { BookingIntentParser.new(provider: mock_provider) }

  describe ".fast_provider" do
    it "uses gemini-3.5-flash-lite when Gemini key is set" do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return("test-key")
      allow(ENV).to receive(:fetch).with("GEMINI_API_KEY").and_return("test-key")

      provider = BookingIntentParser.fast_provider
      expect(provider).to be_a(AI::Providers::GeminiProvider)
      expect(provider.model).to eq("gemini-3.5-flash-lite")
    end

    it "falls back to mock provider when no API keys set" do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return(nil)
      allow(ENV).to receive(:[]).with("ANTHROPIC_API_KEY").and_return(nil)

      provider = BookingIntentParser.fast_provider
      expect(provider).to be_a(AI::Providers::MockProvider)
    end
  end

  describe "#parse" do
    it "returns nil when business has no bookable resources" do
      business_without_resources = create(:business)
      result = parser.parse("I want to book tomorrow at 3pm", business: business_without_resources)
      expect(result).to be_nil
    end

    it "returns nil when AI returns NONE" do
      stub_ai_response("NONE")
      result = parser.parse("What are your hours?", business: business)
      expect(result).to be_nil
    end

    it "returns parsed hash when AI returns valid JSON" do
      json = '{"action": "book", "date": "2026-03-25", "start": "14:00", "customer": "Jane"}'
      stub_ai_response(json)
      result = parser.parse("Book me in tomorrow at 2pm", business: business)

      expect(result).to be_a(Hash)
      expect(result["action"]).to eq("book")
      expect(result["date"]).to eq("2026-03-25")
      expect(result["start"]).to eq("14:00")
      expect(result["customer"]).to eq("Jane")
    end

    it "handles JSON wrapped in code fences" do
      json = "```json\n{\"action\": \"book\", \"date\": \"2026-03-25\"}\n```"
      stub_ai_response(json)
      result = parser.parse("Book tomorrow", business: business)

      expect(result).to be_a(Hash)
      expect(result["action"]).to eq("book")
    end

    it "returns nil on malformed JSON" do
      stub_ai_response("not valid json at all")
      result = parser.parse("Book me in", business: business)
      expect(result).to be_nil
    end
  end

  describe ".schedule_for_dates" do
    it "returns empty string when no dates given" do
      expect(BookingIntentParser.schedule_for_dates(business, [])).to eq("")
    end

    it "returns empty string when no active resources" do
      resource.update!(active: false)
      expect(BookingIntentParser.schedule_for_dates(business, [ "2026-03-25" ])).to eq("")
    end

    it "includes booking schedule header and resource info" do
      result = BookingIntentParser.schedule_for_dates(business, [ "2026-03-25" ])
      expect(result).to include("Booking Schedule")
      expect(result).to include("Tammy")
    end

    it "shows existing bookings for the date" do
      create(:booking, business: business, bookable_resource: resource,
                       customer_name: "Jane",
                       starts_at: Time.zone.parse("2026-03-25 14:00"),
                       ends_at: Time.zone.parse("2026-03-25 15:00"))

      result = BookingIntentParser.schedule_for_dates(business, [ "2026-03-25" ])
      expect(result).to include("Jane")
    end
  end

  private

  def stub_ai_response(text)
    allow(mock_provider).to receive(:draft).and_return(
      AI::Response.new(
        text: text,
        model: "gemini-2.5-flash-lite",
        latency_ms: 30,
        input_tokens: 100,
        output_tokens: 20,
        cost_cents: 0.001
      )
    )
  end
end
