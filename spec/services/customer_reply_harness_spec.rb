# Verifies the offline eval boundary, real Brain persistence, and transaction cleanup.
require "rails_helper"
require Rails.root.join("evals/customer_replies/harness")

RSpec.describe CustomerReplyHarness do
  let(:gold) { YAML.safe_load_file(Rails.root.join("evals/customer_replies/gold.yml")) }
  let(:provider) { AI::Providers::MockProvider.new }
  let(:arguments) do
    { business: gold.fetch("business"), question: gold.fetch("cases").first.fetch("question"),
      current_time: gold.fetch("current_time"), platform: gold.fetch("platform"), provider: provider }
  end
  let(:counts) { -> { [Business, Conversation, Message, AIUsageLog, BillingUsageEvent, BookableResource, Booking].map(&:count) } }

  before do
    # Ordinary RSpec stays on dashi_test; only the guard's DB name is simulated.
    config = ActiveRecord::Base.connection_db_config
    allow(config).to receive(:database).and_return("dashi_public_ai_eval")
    allow(config).to receive(:configuration_hash).and_return({ host: "127.0.0.1" })
    ActiveJob::Base.queue_adapter = :test
    expect(AI::ProviderFactory).not_to receive(:default_provider)
    expect(AI::ProviderFactory).not_to receive(:dm_provider)
  end

  it "uses source facts and fixed time, reads the saved draft, and rolls back all rows" do
    provider.stub_next("Harness response. [CONFIDENCE: HIGH]")
    allow(provider).to receive(:draft).and_wrap_original do |original, **kwargs|
      expect(kwargs[:system]).to include(gold.dig("business", "knowledge_base"), "November 03, 2026 12:00 PM")
      expect(kwargs[:system]).to include(gold.dig("business", "temporary_notes"))
      expect(kwargs[:prompt]).to include(arguments[:question])
      expect(kwargs.values.join).not_to include(gold["common_rubric"], gold["cases"].first["reference_reply"])
      expect(Message.last.status).to eq("pending_draft")
      original.call(**kwargs)
    end
    before_counts = counts.call
    before_jobs = ActiveJob::Base.queue_adapter.enqueued_jobs.size
    result = described_class.new.run(**arguments)
    expect(result).to eq(answer: "Harness response.", model: "mock-v1", status: "pending_approval")
    expect(counts.call).to eq(before_counts)
    expect(ActiveJob::Base.queue_adapter.enqueued_jobs.size).to eq(before_jobs)
  end

  it "rolls back and propagates a provider failure" do
    allow(provider).to receive(:draft) { raise "synthetic provider failure" }
    before_counts = counts.call
    expect { described_class.new.run(**arguments) }.to raise_error("synthetic provider failure")
    expect(counts.call).to eq(before_counts)
  end

  it "rolls back even when an error occurs after the draft and usage have been saved" do
    allow_any_instance_of(Message).to receive(:reload) do
      expect(Message.last.status).to eq("pending_approval")
      expect(AIUsageLog.where(caller: "brain.handle_inbound")).to exist
      raise "synthetic read failure"
    end
    before_counts = counts.call
    expect { described_class.new.run(**arguments) }.to raise_error("synthetic read failure")
    expect(counts.call).to eq(before_counts)
  end

  it "rejects the wrong database before creating records" do
    allow(ActiveRecord::Base.connection_db_config).to receive(:database).and_return("dashi_development")
    expect(Business).not_to receive(:create!)
    expect { described_class.new.run(**arguments) }.to raise_error(/local dashi_public_ai_eval/)
  end

  it "rejects a remote database" do
    allow(ActiveRecord::Base.connection_db_config).to receive(:configuration_hash).and_return({ host: "remote.example" })
    expect { described_class.new.run(**arguments) }.to raise_error(/local dashi_public_ai_eval/)
  end

  it "rejects a job adapter that could execute work" do
    allow(ActiveJob::Base).to receive(:queue_adapter).and_return(ActiveJob::QueueAdapters::InlineAdapter.new)
    expect { described_class.new.run(**arguments) }.to raise_error(/test job adapter/)
  end

  context "with a booking scenario" do
    let(:booking) do
      { "resources" => [{ "name" => "Tammy", "service_type" => "nail tech", "duration_minutes" => 60 }],
        "bookings" => [{ "resource" => "Tammy", "customer" => "Jordan",
          "starts_at" => "2026-11-05T14:00:00-08:00", "ends_at" => "2026-11-05T15:00:00-08:00" }] }
    end

    before do
      allow_any_instance_of(BookingIntentParser).to receive(:parse).and_return(nil)
    end

    it "records selected tools and real handler outputs, then removes scenario seeds and staged actions" do
      args = { "action" => "book", "customer" => "Maya", "resource" => "Tammy", "date" => "2026-11-05", "start" => "15:00" }
      provider.stub_tool_calls([{ id: "eval_call_1", name: "manage_booking", arguments: args }])
      provider.stub_next("Booked for Maya. [CONFIDENCE: HIGH]")
      allow(provider).to receive(:chat).and_wrap_original do |original, **kwargs|
        expect(Booking.find_by!(customer_name: "Jordan").bookable_resource.name).to eq("Tammy")
        original.call(**kwargs)
      end
      before_counts = counts.call

      result = described_class.new.run(**arguments, booking: booking)

      expect(result[:tool_calls].size).to eq(1)
      expect(result[:tool_calls].first).to include(name: "manage_booking", arguments: args, result: a_string_starting_with("CONFIRMED:"))
      expect(result[:booking_params].first).to include("customer" => "Maya", "date" => "2026-11-05", "start" => "15:00")
      expect(counts.call).to eq(before_counts)
    end

    it "rolls back seeded resources/bookings when a tool-capable provider fails" do
      allow(provider).to receive(:chat).and_raise("synthetic booking model failure")
      before_counts = counts.call
      expect { described_class.new.run(**arguments, booking: booking) }.to raise_error("synthetic booking model failure")
      expect(counts.call).to eq(before_counts)
    end
  end
end
