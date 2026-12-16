require "rails_helper"

RSpec.describe SyncBookableResourcesJob, type: :job do
  let(:business) { create(:business, knowledge_base: kb_text) }
  let(:kb_text) { "## Staff\n- Tammy (nail tech, 60 min)\n- Lisa (nail tech, 45 min)" }
  let(:provider) { instance_double(AI::Providers::MockProvider) }

  before do
    allow(Brain).to receive(:default_provider).and_return(provider)
  end

  describe "#perform" do
    context "when KB has bookable resources" do
      before do
        allow(provider).to receive(:draft).and_return(
          AI::Response.new(
            text: '[{"name": "Tammy", "service_type": "nail tech", "duration_minutes": 60}, {"name": "Lisa", "service_type": "nail tech", "duration_minutes": 45}]',
            model: "mock", latency_ms: 100, input_tokens: 50, output_tokens: 50, cost_cents: 0.0
          )
        )
      end

      it "creates bookable resources from AI extraction" do
        expect { described_class.perform_now(business.id) }
          .to change { business.bookable_resources.count }.from(0).to(2)

        tammy = business.bookable_resources.find_by(name: "Tammy")
        expect(tammy.service_type).to eq("nail tech")
        expect(tammy.duration_minutes).to eq(60)
        expect(tammy.active).to be true
      end
    end

    context "when a resource is removed from KB" do
      let!(:tammy) { create(:bookable_resource, business: business, name: "Tammy", active: true) }
      let!(:lisa) { create(:bookable_resource, business: business, name: "Lisa", active: true) }

      before do
        allow(provider).to receive(:draft).and_return(
          AI::Response.new(
            text: '[{"name": "Lisa", "service_type": "nail tech", "duration_minutes": 45}]',
            model: "mock", latency_ms: 100, input_tokens: 50, output_tokens: 50, cost_cents: 0.0
          )
        )
      end

      it "voids the removed resource" do
        described_class.perform_now(business.id)
        expect(tammy.reload.active).to be false
        expect(lisa.reload.active).to be true
      end

      it "notifies owner if voided resource has future bookings" do
        create(:booking, business: business, bookable_resource: tammy,
                         starts_at: 2.days.from_now, ends_at: 2.days.from_now + 1.hour)

        adapter = instance_double(Outbound::SmsAdapter)
        allow(Outbound::SmsAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:send_raw)

        described_class.perform_now(business.id)

        expect(adapter).to have_received(:send_raw).with(business, /Tammy.*1 upcoming/)
      end

      it "does not notify if voided resource has no future bookings" do
        adapter = instance_double(Outbound::SmsAdapter)
        allow(Outbound::SmsAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:send_raw)

        described_class.perform_now(business.id)

        expect(adapter).not_to have_received(:send_raw)
      end
    end

    context "when a previously voided resource reappears in KB" do
      let!(:tammy) { create(:bookable_resource, business: business, name: "Tammy", active: false) }

      before do
        allow(provider).to receive(:draft).and_return(
          AI::Response.new(
            text: '[{"name": "Tammy", "service_type": "nail tech", "duration_minutes": 60}]',
            model: "mock", latency_ms: 100, input_tokens: 50, output_tokens: 50, cost_cents: 0.0
          )
        )
      end

      it "reactivates the resource" do
        described_class.perform_now(business.id)
        expect(tammy.reload.active).to be true
      end
    end

    context "when AI returns unparseable JSON" do
      before do
        allow(provider).to receive(:draft).and_return(
          AI::Response.new(
            text: "I couldn't find any resources", model: "mock",
            latency_ms: 100, input_tokens: 50, output_tokens: 50, cost_cents: 0.0
          )
        )
      end

      it "skips sync without errors" do
        create(:bookable_resource, business: business, name: "Tammy", active: true)
        expect { described_class.perform_now(business.id) }.not_to raise_error
        expect(business.bookable_resources.active.count).to eq(1)
      end
    end

    context "when KB is blank" do
      let(:kb_text) { "" }

      it "skips without errors" do
        expect { described_class.perform_now(business.id) }.not_to raise_error
      end
    end

    context "when AI wraps JSON in markdown code fences" do
      before do
        allow(provider).to receive(:draft).and_return(
          AI::Response.new(
            text: "```json\n[{\"name\": \"Tammy\", \"service_type\": \"nail tech\", \"duration_minutes\": 60}]\n```",
            model: "mock", latency_ms: 100, input_tokens: 50, output_tokens: 50, cost_cents: 0.0
          )
        )
      end

      it "strips the fences and parses correctly" do
        expect { described_class.perform_now(business.id) }
          .to change { business.bookable_resources.count }.from(0).to(1)
      end
    end
  end
end
