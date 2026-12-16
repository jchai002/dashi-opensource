require "rails_helper"

RSpec.describe OperationsAgentService do
  let(:business) { create(:business, timezone: "America/Los_Angeles", knowledge_base: "## About\nTest restaurant") }
  let(:mock_provider) { AI::Providers::MockProvider.new }
  let(:service) { described_class.new(provider: mock_provider) }

  describe "#reply" do
    it "stores user and assistant messages" do
      result = service.reply(business, "Hello Dashi", channel: "telegram")

      expect(business.assistant_messages.count).to eq(2)
      expect(business.assistant_messages.where(role: "user").last.content).to eq("Hello Dashi")
      expect(business.assistant_messages.where(role: "user").last.channel).to eq("telegram")
      expect(result).to be_a(AssistantMessage)
      expect(result.role).to eq("assistant")
      expect(result.channel).to eq("telegram")
    end

    it "defaults channel to web" do
      service.reply(business, "Hello")
      expect(business.assistant_messages.where(role: "user").last.channel).to eq("web")
    end
  end

  describe "tool selection" do
    it "includes manage_booking when business has active resources" do
      create(:bookable_resource, :table, business: business)
      tools = service.send(:tools_for_business, business)
      tool_names = tools.map { |t| t[:name] }
      expect(tool_names).to include("manage_booking")
    end

    it "excludes manage_booking when business has no resources" do
      tools = service.send(:tools_for_business, business)
      tool_names = tools.map { |t| t[:name] }
      expect(tool_names).not_to include("manage_booking")
      expect(tool_names).to include("update_knowledge_base", "update_temporary_notes")
    end

    it "includes KB suggestion tools when pending suggestions exist" do
      msg = create(:message, conversation: create(:conversation, business: business))
      create(:kb_suggestion, business: business, message: msg, status: :pending, suggested_update: "new hours")

      tools = service.send(:tools_for_business, business)
      tool_names = tools.map { |t| t[:name] }
      expect(tool_names).to include("accept_kb_suggestion", "reject_kb_suggestion")
    end
  end

  describe "tool handlers" do
    describe "manage_booking — book" do
      let!(:resource) { create(:bookable_resource, :table, business: business) }

      it "creates a booking with the specified resource" do
        result = service.send(:handle_manage_booking, business, {
          "action" => "book",
          "customer" => "Tom",
          "date" => "2026-04-01",
          "start" => "12:00",
          "resource" => "Table 1"
        })

        expect(result).to include("Tom")
        expect(result).to include("Table 1")
        booking = business.bookings.last
        expect(booking.customer_name).to eq("Tom")
        expect(booking.bookable_resource).to eq(resource)
        expect(booking.booked_by).to eq("owner")
      end

      it "auto-assigns resource when none specified" do
        result = service.send(:handle_manage_booking, business, {
          "action" => "book",
          "customer" => "Sarah",
          "date" => "2026-04-01",
          "start" => "14:00"
        })

        expect(result).to include("Sarah")
        expect(business.bookings.last.bookable_resource).to eq(resource)
      end

      it "saves customer contact when provided" do
        service.send(:handle_manage_booking, business, {
          "action" => "book",
          "customer" => "Alex",
          "date" => "2026-04-01",
          "start" => "10:00",
          "contact" => "555-1234"
        })

        expect(business.bookings.last.customer_contact).to eq("555-1234")
      end
    end

    describe "manage_booking — cancel" do
      let!(:resource) { create(:bookable_resource, :table, business: business) }
      let(:zone) { ActiveSupport::TimeZone["America/Los_Angeles"] }
      let!(:booking) do
        create(:booking, business: business, bookable_resource: resource,
               customer_name: "Tom",
               starts_at: zone.parse("2026-04-01 12:00"),
               ends_at: zone.parse("2026-04-01 13:00"))
      end

      it "cancels a matching booking" do
        result = service.send(:handle_manage_booking, business, {
          "action" => "cancel",
          "customer" => "Tom",
          "date" => "2026-04-01",
          "start" => "12:00"
        })

        expect(result).to include("Cancelled")
        expect(booking.reload.status).to eq("cancelled")
      end

      it "reports when no matching booking found" do
        result = service.send(:handle_manage_booking, business, {
          "action" => "cancel",
          "date" => "2026-04-01",
          "start" => "18:00"
        })

        expect(result).to include("No matching booking")
      end
    end

    describe "manage_booking — restore" do
      let!(:resource) { create(:bookable_resource, :table, business: business) }
      let(:zone) { ActiveSupport::TimeZone["America/Los_Angeles"] }
      let!(:booking) do
        create(:booking, business: business, bookable_resource: resource,
               customer_name: "Tom", status: :cancelled,
               starts_at: zone.parse("2026-04-01 12:00"),
               ends_at: zone.parse("2026-04-01 13:00"))
      end

      it "restores the most recent cancelled booking for a customer" do
        result = service.send(:handle_manage_booking, business, {
          "action" => "restore",
          "customer" => "Tom"
        })

        expect(result).to include("Restored")
        expect(result).to include("Tom")
        expect(booking.reload.status).to eq("confirmed")
      end

      it "reports when no cancelled booking found" do
        result = service.send(:handle_manage_booking, business, {
          "action" => "restore",
          "customer" => "Nobody"
        })

        expect(result).to include("No cancelled booking")
      end
    end

    describe "manage_booking — query" do
      let!(:resource) { create(:bookable_resource, :table, business: business) }

      it "returns schedule for the requested dates" do
        result = service.send(:handle_manage_booking, business, {
          "action" => "query",
          "dates" => Date.current.to_s
        })

        expect(result).to include("Booking Schedule")
        expect(result).to include("Table 1")
      end
    end

    describe "manage_booking — lookup" do
      let!(:resource) { create(:bookable_resource, :table, business: business) }
      let(:zone) { ActiveSupport::TimeZone["America/Los_Angeles"] }
      let!(:booking) do
        create(:booking, business: business, bookable_resource: resource,
               customer_name: "Tom",
               starts_at: 1.day.from_now,
               ends_at: 1.day.from_now + 1.hour)
      end

      it "finds upcoming bookings by customer name" do
        result = service.send(:handle_manage_booking, business, {
          "action" => "lookup",
          "customer" => "Tom"
        })

        expect(result).to include("Tom")
        expect(result).to include("1 booking")
      end

      it "reports when no bookings found" do
        result = service.send(:handle_manage_booking, business, {
          "action" => "lookup",
          "customer" => "Nobody"
        })

        expect(result).to include("No upcoming bookings")
      end
    end

    describe "update_temporary_notes" do
      it "appends to existing notes with resolved dates" do
        business.update!(temporary_notes: "- Closed Sunday")

        result = service.send(:handle_update_tn, business, {
          "situation" => "king crab out of stock",
          "date_expression" => "next Friday"
        })

        expect(result).to include("Added to temporary notes")
        expect(business.reload.temporary_notes).to include("King crab out of stock")
        expect(business.temporary_notes).to include("Closed Sunday")
        # Should contain a real date, not "next Friday"
        expect(business.temporary_notes).to match(/\w+ \d+, \d{4}/)
      end

      it "handles date ranges" do
        result = service.send(:handle_update_tn, business, {
          "situation" => "closed for renovation",
          "date_expression" => "next Monday",
          "end_date_expression" => "next Friday"
        })

        expect(result).to include("Added to temporary notes")
        expect(business.reload.temporary_notes).to include("–")
      end

      it "rejects unparseable dates" do
        result = service.send(:handle_update_tn, business, {
          "situation" => "closed",
          "date_expression" => "gibberish nonsense"
        })

        expect(result).to include("Could not understand date")
      end
    end

    describe "accept_kb_suggestion" do
      it "accepts the suggestion and enqueues apply job" do
        msg = create(:message, conversation: create(:conversation, business: business))
        suggestion = create(:kb_suggestion, business: business, message: msg,
                           status: :pending, suggested_update: "New hours 9-5")

        result = service.send(:handle_accept_suggestion, business, {
          "suggestion_id" => suggestion.id.to_s
        })

        expect(result).to include("accepted")
        expect(suggestion.reload.status).to eq("accepted")
      end

      it "reports when suggestion not found" do
        result = service.send(:handle_accept_suggestion, business, {
          "suggestion_id" => "99999"
        })

        expect(result).to include("not found")
      end
    end

  end

  describe "system prompt" do
    it "includes KB and TN" do
      business.update!(temporary_notes: "- Closed Sunday for event")
      prompt = service.send(:build_system_prompt, business)

      expect(prompt).to include("Test restaurant")
      expect(prompt).to include("Closed Sunday for event")
    end

    it "includes bookable resources when present" do
      create(:bookable_resource, :table, business: business)
      prompt = service.send(:build_system_prompt, business)

      expect(prompt).to include("Table 1")
      expect(prompt).to include("Bookable Resources")
    end

    it "includes pending KB suggestions" do
      msg = create(:message, conversation: create(:conversation, business: business))
      create(:kb_suggestion, business: business, message: msg,
             status: :pending, suggested_update: "Prices updated")

      prompt = service.send(:build_system_prompt, business)
      expect(prompt).to include("Pending KB Suggestions")
      expect(prompt).to include("Prices updated")
    end
  end
end
