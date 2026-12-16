require "rails_helper"

RSpec.describe Conversation, type: :model do
  describe "associations" do
    it { should belong_to(:business) }
    it { should have_many(:messages).dependent(:destroy) }
  end

  describe "validations" do
    it { should validate_presence_of(:platform) }
    it { should validate_presence_of(:platform_conversation_id) }

    context "uniqueness" do
      subject { create(:conversation) }
      it { should validate_uniqueness_of(:platform_conversation_id).scoped_to([:business_id, :platform]) }
    end
  end

  describe "enums" do
    it { should define_enum_for(:status).with_values(active: 0, archived: 1) }
  end
end
