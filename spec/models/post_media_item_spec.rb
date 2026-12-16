require "rails_helper"

RSpec.describe PostMediaItem, type: :model do
  describe "associations" do
    it { should belong_to(:generated_post) }
    it { should belong_to(:media_item) }
  end

  describe "validations" do
    subject { create(:post_media_item) }

    it { should validate_uniqueness_of(:generated_post_id).scoped_to(:media_item_id) }
  end
end
