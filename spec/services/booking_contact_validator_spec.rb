# Verifies that only customer-supplied contacts can cross the booking write boundary.
require "rails_helper"

RSpec.describe BookingContactValidator do
  let(:business) { create(:business, knowledge_base: "Business phone: 202-555-0123") }
  let(:conversation) { create(:conversation, business: business) }
  let(:message) { create(:message, conversation: conversation, content: "Book tomorrow; my number is +1 (415) 555-0188.") }
  subject(:validator) { described_class.new(message) }

  it "accepts a number supplied by the customer despite formatting differences" do
    expect(validator.valid?("+14155550188")).to be(true)
  end

  it "accepts an international customer number without assuming a country" do
    message.update!(content: "My number is +44 20 7946 0958")
    expect(validator.valid?("+442079460958")).to be(true)
  end

  it "rejects a number found only in the business KB" do
    expect(validator.valid?("202-555-0123")).to be(false)
  end

  it "accepts the business number if the customer actually supplies it" do
    message.update!(content: "Use 202-555-0123 for my appointment")
    expect(validator.valid?("2025550123")).to be(true)
  end

  it "accepts a number from an earlier inbound message in the same conversation" do
    create(:message, conversation: conversation, content: "Call 510-555-1234")
    current = create(:message, conversation: conversation, content: "Book tomorrow")
    expect(described_class.new(current).valid?("5105551234")).to be(true)
  end

  it "rejects numbers present only in outbound replies or an AI draft" do
    create(:message, conversation: conversation, direction: :outbound, content: "Call 202-555-0123")
    message.update!(ai_draft: "Call 202-555-0123")
    expect(validator.valid?("2025550123")).to be(false)
  end

  it "rejects a number from another conversation" do
    create(:message, content: "Call 202-555-0123")
    expect(validator.valid?("2025550123")).to be(false)
  end

  it "does not use messages received after the message being processed" do
    message
    create(:message, conversation: conversation, content: "Call 202-555-0123")
    expect(validator.valid?("2025550123")).to be(false)
  end

  it "rejects a matching fragment of a different longer number" do
    expect(validator.valid?("4155550188")).to be(false)
  end

  it "does not use application-generated synthetic inbound messages" do
    create(:message, conversation: conversation, content: "[SYSTEM: Contact 202-555-0123]")
    expect(validator.valid?("2025550123")).to be(false)
  end

  it "accepts customer email case-insensitively but rejects a different address" do
    message.update!(content: "Please use Maya@example.com.")
    expect(validator.valid?("maya@EXAMPLE.com")).to be(true)
    expect(validator.valid?("other@example.com")).to be(false)
  end

  it "allows an omitted optional contact but rejects unsupported text" do
    expect(validator.valid?(nil)).to be(true)
    expect(validator.valid?("")).to be(true)
    expect(validator.valid?("unknown")).to be(false)
  end
end
