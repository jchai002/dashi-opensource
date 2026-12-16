require "rails_helper"

RSpec.describe Message, type: :model do
  describe "associations" do
    it { should belong_to(:conversation) }
    it { should have_one(:business).through(:conversation) }
  end

  describe "enums" do
    it { should define_enum_for(:direction).with_values(inbound: 0, outbound: 1) }
    it do
      should define_enum_for(:status).with_values(
        unprocessed: 0,
        pending_draft: 1,
        draft_failed: 2,
        pending_approval: 3,
        revising: 4,
        approved: 5,
        rejected: 6,
        expired: 7,
        sent: 8,
        send_failed: 9,
        no_response: 10
      )
    end
  end

  describe "validations" do
    it "requires content for inbound messages" do
      message = build(:message, direction: :inbound, content: nil)
      expect(message).not_to be_valid
    end

    it "allows blank content for outbound messages" do
      message = build(:message, direction: :outbound, content: nil)
      expect(message).to be_valid
    end
  end

  describe "scopes" do
    it ".pending returns pending_approval messages" do
      pending_msg = create(:message, :with_draft)
      _draft_msg = create(:message)
      expect(Message.pending).to eq([pending_msg])
    end

    it ".for_business returns messages belonging to the business" do
      business = create(:business)
      other_business = create(:business)
      conv = create(:conversation, business: business)
      other_conv = create(:conversation, business: other_business)
      msg = create(:message, conversation: conv)
      _other_msg = create(:message, conversation: other_conv)

      expect(Message.for_business(business)).to eq([msg])
    end

    it ".recent_in_conversation returns last 30 ordered by created_at desc" do
      conversation = create(:conversation)
      messages = 32.times.map { |i| create(:message, conversation: conversation, created_at: i.hours.ago) }
      recent = Message.where(conversation: conversation).recent_in_conversation
      expect(recent.count).to eq(30)
      expect(recent.first.created_at).to be > recent.last.created_at
    end
  end
end
