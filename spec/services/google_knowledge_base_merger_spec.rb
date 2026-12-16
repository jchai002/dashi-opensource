require "rails_helper"

RSpec.describe GoogleKnowledgeBaseMerger do
  let(:business) { create(:business, knowledge_base: existing_kb) }

  let(:google_location_data) do
    {
      "title" => "Sunny Nails",
      "profile" => { "description" => "Best nail salon in town" },
      "categories" => { "primaryCategory" => { "displayName" => "Nail Salon" } },
      "storefrontAddress" => {
        "addressLines" => ["123 Main St"],
        "locality" => "Fremont",
        "administrativeArea" => "CA",
        "postalCode" => "94538"
      },
      "phoneNumbers" => { "primaryPhone" => "+15105551234" },
      "websiteUri" => "https://sunnynails.com",
      "regularHours" => {
        "periods" => [
          { "openDay" => "MONDAY", "openTime" => { "hours" => 9, "minutes" => 0 }, "closeTime" => { "hours" => 18, "minutes" => 0 } },
          { "openDay" => "TUESDAY", "openTime" => { "hours" => 9, "minutes" => 0 }, "closeTime" => { "hours" => 18, "minutes" => 0 } }
        ]
      }
    }
  end

  describe "#call" do
    context "when knowledge_base is blank" do
      let(:existing_kb) { nil }

      it "populates the knowledge base from Google data" do
        described_class.new(business, google_location_data).call

        business.reload
        expect(business.knowledge_base).to include("# Sunny Nails")
        expect(business.knowledge_base).to include("Best nail salon in town")
        expect(business.knowledge_base).to include("**Category:** Nail Salon")
        expect(business.knowledge_base).to include("123 Main St")
        expect(business.knowledge_base).to include("Fremont, CA 94538")
        expect(business.knowledge_base).to include("**Phone:** +15105551234")
        expect(business.knowledge_base).to include("**Website:** https://sunnynails.com")
        expect(business.knowledge_base).to include("## Hours")
        expect(business.knowledge_base).to include("Monday: 9:00 AM - 6:00 PM")
        expect(business.knowledge_base).to include("Tuesday: 9:00 AM - 6:00 PM")
      end

      it "handles empty string knowledge_base the same as nil" do
        business.update!(knowledge_base: "")

        described_class.new(business, google_location_data).call

        business.reload
        expect(business.knowledge_base).to include("# Sunny Nails")
      end
    end

    context "when knowledge_base already has content" do
      let(:existing_kb) { "# My Salon\nWe do great nails." }

      let(:mock_provider) { instance_double(AI::Provider) }
      let(:ai_response) do
        AI::Response.new(
          text: "# My Salon\nWe do great nails.\n\n**Phone:** +15105551234",
          model: "test-model",
          latency_ms: 100,
          input_tokens: 200,
          output_tokens: 50,
          cost_cents: 0.01
        )
      end

      before do
        allow(Brain).to receive(:default_provider).and_return(mock_provider)
        allow(mock_provider).to receive(:draft).and_return(ai_response)
      end

      it "merges Google data into existing KB via AI" do
        described_class.new(business, google_location_data).call

        business.reload
        expect(business.knowledge_base).to include("# My Salon")
        expect(business.knowledge_base).to include("**Phone:** +15105551234")

        expect(mock_provider).to have_received(:draft).with(
          prompt: a_string_including("existing knowledge base", "Google Business Profile"),
          system: a_string_including("merge"),
          max_tokens: nil
        )
      end
    end

    context "when Google data is empty" do
      let(:existing_kb) { "# My Salon" }

      it "does not modify the knowledge base" do
        described_class.new(business, {}).call

        business.reload
        expect(business.knowledge_base).to eq("# My Salon")
      end
    end

    context "when AI merge fails" do
      let(:existing_kb) { "# My Salon\nExisting content." }

      before do
        allow(Brain).to receive(:default_provider).and_raise(StandardError, "API down")
      end

      it "logs the error and preserves existing KB" do
        expect(Rails.logger).to receive(:error).with(/KB merge failed.*API down/)

        described_class.new(business, google_location_data).call

        business.reload
        expect(business.knowledge_base).to eq("# My Salon\nExisting content.")
      end
    end

    context "with partial Google data" do
      let(:existing_kb) { nil }

      it "formats only the fields that are present" do
        minimal_data = { "title" => "Quick Cuts" }

        described_class.new(business, minimal_data).call

        business.reload
        expect(business.knowledge_base).to eq("# Quick Cuts")
        expect(business.knowledge_base).not_to include("## Location")
        expect(business.knowledge_base).not_to include("## Hours")
      end
    end
  end
end
