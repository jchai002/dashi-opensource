require "rails_helper"

RSpec.describe GeneratedPost, type: :model do
  describe "validations" do
    it { should belong_to(:business) }
    it { should validate_presence_of(:platform) }
    it { should validate_inclusion_of(:platform).in_array(GeneratedPost::PLATFORMS) }
  end

  describe "associations" do
    it { should have_many(:post_media_items).dependent(:destroy) }
    it { should have_many(:media_items).through(:post_media_items) }
  end

  describe "enums" do
    it { should define_enum_for(:status).with_values(analyzing: 0, planning: 1, rendering: 2, ready: 3, posted: 4, failed: 5) }
    it { should define_enum_for(:content_type).with_values(photo_post: 0, slideshow: 1, ai_video: 2) }
    it { should define_enum_for(:source).with_values(manual: 0, scheduled: 1).with_prefix }
  end

  describe "#slide_count" do
    it "returns the number of slides in the spec" do
      post = build(:generated_post, :ready)
      expect(post.slide_count).to eq(2)
    end

    it "returns 0 when no spec" do
      post = build(:generated_post)
      expect(post.slide_count).to eq(0)
    end
  end

  describe "#estimated_duration_sec" do
    it "sums slide durations from the spec" do
      post = build(:generated_post, :ready)
      expect(post.estimated_duration_sec).to eq(7) # 4 + 3
    end
  end

  describe "#final_text" do
    it "returns the post_body" do
      post = build(:generated_post, :ready)
      expect(post.final_text).to eq(post.post_body)
    end
  end
end
