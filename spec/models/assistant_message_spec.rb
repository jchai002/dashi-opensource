require "rails_helper"

RSpec.describe AssistantMessage, type: :model do
  describe "validations" do
    it { is_expected.to belong_to(:business) }
    it { is_expected.to validate_presence_of(:content) }
    it { is_expected.to validate_inclusion_of(:role).in_array(%w[user assistant]) }
  end

  describe ".chronological" do
    it "returns messages in creation order" do
      business = create(:business)
      first  = create(:assistant_message, business: business, created_at: 1.minute.ago)
      second = create(:assistant_message, business: business, created_at: Time.current)

      expect(AssistantMessage.chronological).to eq([first, second])
    end
  end
end
