# Verifies reply delivery and execution of approved booking actions, including contact provenance.
require "rails_helper"

RSpec.describe PostResponseJob, type: :job do
  describe "#perform" do
    context "facebook platform" do
      let(:conversation) { create(:conversation, platform: "facebook") }
      let(:message) { create(:message, :approved, conversation: conversation) }

      it "prepares a Facebook reply without sending inside the approval job" do
        adapter = instance_double(Outbound::FacebookReplyAdapter)
        allow(Outbound::FacebookReplyAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:deliver_reply)

        PostResponseJob.perform_now(message.id)

        expect(message.reload.outbound_delivery).to be_pending
        expect(adapter).not_to have_received(:deliver_reply)
      end
    end

    context "instagram platform" do
      let(:conversation) { create(:conversation, platform: "instagram") }
      let(:message) { create(:message, :approved, conversation: conversation) }

      it "prepares an Instagram reply without sending inside the approval job" do
        adapter = instance_double(Outbound::InstagramReplyAdapter)
        allow(Outbound::InstagramReplyAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:deliver_reply)

        PostResponseJob.perform_now(message.id)

        expect(message.reload.outbound_delivery).to be_pending
        expect(adapter).not_to have_received(:deliver_reply)
      end
    end

    it "does nothing if message is not approved" do
      message = create(:message, :with_draft) # pending_approval
      expect(Outbound::FacebookReplyAdapter).not_to receive(:new)
      PostResponseJob.perform_now(message.id)
    end

    it "handles unknown platform gracefully" do
      conversation = create(:conversation, platform: "twitter")
      message = create(:message, :approved, conversation: conversation)

      # retry_on catches the ArgumentError; just verify it doesn't blow up
      expect { PostResponseJob.perform_now(message.id) }.not_to raise_error
    end

    context "booking creation" do
      let(:business) { create(:business, timezone: "Pacific Time (US & Canada)") }
      let(:resource) { create(:bookable_resource, :nail_tech, business: business) }
      let(:conversation) { create(:conversation, platform: "facebook", business: business, customer_name: "Jane") }

      let(:booking_params) do
        {
          "action" => "book",
          "resource" => "Tammy",
          "date" => Date.tomorrow.to_s,
          "start" => "14:00",
          "end" => "15:00",
          "customer" => "Jane",
          "service" => "Manicure",
          "contact" => "510-555-1234"
        }
      end

      let(:message) do
        create(:message, :approved, conversation: conversation, booking_params: booking_params,
          content: "I'm Jane. Please book tomorrow at 2pm. My number is (510) 555-1234.")
      end

      before do
        resource # ensure resource exists
        adapter = instance_double(Outbound::FacebookReplyAdapter)
        allow(Outbound::FacebookReplyAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:deliver_reply) do |msg|
          msg.update!(status: :sent)
        end
      end

      it "commits the booking and pending confirmation before sending" do
        expect { PostResponseJob.perform_now(message.id) }
          .to change { Booking.count }.by(1)

        expect(message.reload.outbound_delivery).to be_pending
        expect(message.outbound_delivery.body).to eq(message.ai_draft)
        expect(Outbound::FacebookReplyAdapter).not_to have_received(:new)
        booking = Booking.last
        expect(booking.bookable_resource).to eq(resource)
        expect(booking.customer_name).to eq("Jane")
        expect(booking.customer_contact).to eq("510-555-1234")
        expect(booking.notes).to eq("Manicure")
        expect(booking.booked_by).to eq("ai")
        expect(booking.confirmed?).to be true
      end

      it "does not depend on platform availability to save the booking" do
        adapter = instance_double(Outbound::FacebookReplyAdapter)
        allow(Outbound::FacebookReplyAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:deliver_reply) # doesn't set sent status

        expect { PostResponseJob.perform_now(message.id) }
          .to change { Booking.count }.by(1)
        expect(message.reload.outbound_delivery).to be_pending
      end

      it "drops an unsupported contact from legacy/edited params but keeps the approved booking" do
        business.update!(knowledge_base: "Business phone: 202-555-0123")
        message.update!(booking_params: booking_params.merge("contact" => "202-555-0123"))

        expect { PostResponseJob.perform_now(message.id) }.to change(Booking, :count).by(1)
        expect(Booking.last.customer_contact).to be_nil
        expect(Booking.last.customer_name).to eq("Jane")
      end

      it "does not create booking on conflict" do
        zone = ActiveSupport::TimeZone["Pacific Time (US & Canada)"]
        create(:booking, business: business, bookable_resource: resource,
                         starts_at: zone.parse("#{Date.tomorrow} 14:00:00"),
                         ends_at: zone.parse("#{Date.tomorrow} 15:00:00"))

        expect { PostResponseJob.perform_now(message.id) }
          .not_to change { Booking.count }
      end

      it "rolls back the booking if the confirmation cannot be saved" do
        message.update!(ai_draft: "", owner_response: nil)
        expect { PostResponseJob.perform_now(message.id) }.not_to change(Booking, :count)
        expect(message.reload).to be_send_failed
        expect(message.outbound_delivery).to be_nil
        expect(Outbound::FacebookReplyAdapter).not_to have_received(:new)
      end

      it "reuses the same booking and frozen confirmation on duplicate jobs" do
        PostResponseJob.perform_now(message.id)
        message.update!(ai_draft: "A later edit", owner_response: "A later edit")
        expect { PostResponseJob.perform_now(message.id) }.not_to change(Booking, :count)
        expect(message.reload.outbound_delivery.body).not_to eq("A later edit")
        expect(OutboundDelivery.where(message: message).count).to eq(1)
      end

      it "does not apply the same plan after a confirmed delivery failure" do
        PostResponseJob.perform_now(message.id)
        message.outbound_delivery.update!(status: :failed)
        expect { PostResponseJob.perform_now(message.id) }.not_to change(Booking, :count)
        expect(message.outbound_delivery.reload).to be_pending
      end

      it "keeps an existing appointment when a reschedule target conflicts" do
        zone = business.time_zone_object
        original = create(:booking, business: business, bookable_resource: resource,
          customer_name: "Jane", starts_at: zone.parse("#{Date.tomorrow} 12:00"),
          ends_at: zone.parse("#{Date.tomorrow} 13:00"))
        create(:booking, business: business, bookable_resource: resource,
          customer_name: "Other", starts_at: zone.parse("#{Date.tomorrow} 14:00"),
          ends_at: zone.parse("#{Date.tomorrow} 15:00"))
        message.update!(booking_params: [
          { "action" => "cancel", "customer" => "Jane", "date" => Date.tomorrow.to_s, "start" => "12:00" },
          booking_params
        ])
        expect { PostResponseJob.perform_now(message.id) }.not_to change(Booking, :count)
        expect(original.reload).to be_confirmed
        expect(message.reload).to be_send_failed
        expect(message.outbound_delivery).to be_nil
        expect(Outbound::FacebookReplyAdapter).not_to have_received(:new)
      end

      it "falls back to conversation customer_name when not in params" do
        message.update!(booking_params: booking_params.except("customer"))
        PostResponseJob.perform_now(message.id)

        expect(Booking.last.customer_name).to eq("Jane")
      end

      it "resolves single resource when name not specified" do
        message.update!(booking_params: booking_params.except("resource"))
        PostResponseJob.perform_now(message.id)

        expect(Booking.last.bookable_resource).to eq(resource)
      end
    end

    context "booking cancellation" do
      let(:business) { create(:business, timezone: "Pacific Time (US & Canada)") }
      let(:resource) { create(:bookable_resource, :nail_tech, business: business) }
      let(:conversation) { create(:conversation, platform: "facebook", business: business) }

      let(:cancel_params) do
        {
          "action" => "cancel",
          "date" => Date.tomorrow.to_s,
          "start" => "14:00",
          "customer" => "Jane"
        }
      end

      let(:message) do
        create(:message, :approved, conversation: conversation, booking_params: cancel_params)
      end

      before do
        adapter = instance_double(Outbound::FacebookReplyAdapter)
        allow(Outbound::FacebookReplyAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:deliver_reply) { |msg| msg.update!(status: :sent) }
      end

      it "cancels a matching booking" do
        zone = ActiveSupport::TimeZone["Pacific Time (US & Canada)"]
        booking = create(:booking, business: business, bookable_resource: resource,
                                   customer_name: "Jane",
                                   starts_at: zone.parse("#{Date.tomorrow} 14:00:00"),
                                   ends_at: zone.parse("#{Date.tomorrow} 15:00:00"))

        PostResponseJob.perform_now(message.id)
        expect(booking.reload.cancelled?).to be true
      end
    end
  end
end
