require "rails_helper"

RSpec.describe CrossPost, type: :model do
  describe "associations" do
    it { should belong_to(:business) }
    it { should have_many(:content_adaptations).dependent(:destroy) }
  end

  describe "enums" do
    it do
      should define_enum_for(:status).with_values(
        pending: 0,
        parsing: 1,
        parsed: 2,
        failed: 3
      )
    end
  end

  describe "validations" do
    it { should validate_presence_of(:source_platform) }

    it "allows xiaohongshu as source_platform" do
      item = build(:cross_post, source_platform: "xiaohongshu")
      expect(item).to be_valid
    end

    it "allows douyin as source_platform" do
      item = build(:cross_post, source_platform: "douyin")
      expect(item).to be_valid
    end

    it "rejects unsupported source_platform" do
      item = build(:cross_post, source_platform: "twitter")
      expect(item).not_to be_valid
      expect(item.errors[:source_platform]).to include("twitter is not a supported platform")
    end
  end

  describe "jsonb defaults" do
    let(:item) { create(:cross_post) }

    it "defaults raw_data to empty hash" do
      item = CrossPost.create!(business: create(:business), source_platform: "xiaohongshu")
      expect(item.raw_data).to eq({})
    end

    it "defaults parsed_content to empty hash" do
      item = CrossPost.create!(business: create(:business), source_platform: "xiaohongshu")
      expect(item.parsed_content).to eq({})
    end

    it "defaults media_paths to empty array" do
      item = CrossPost.create!(business: create(:business), source_platform: "xiaohongshu")
      expect(item.media_paths).to eq([])
    end
  end

  describe "scopes" do
    it ".recent returns items ordered by created_at desc" do
      old_item = create(:cross_post, created_at: 2.days.ago)
      new_item = create(:cross_post, created_at: 1.hour.ago)
      expect(CrossPost.recent).to eq([new_item, old_item])
    end

    it ".for_platform filters by source_platform" do
      xhs_item = create(:cross_post, source_platform: "xiaohongshu")
      _douyin_item = create(:cross_post, :douyin)
      expect(CrossPost.for_platform("xiaohongshu")).to eq([xhs_item])
    end
  end

  describe "factory traits" do
    it "creates a valid default item" do
      expect(build(:cross_post)).to be_valid
    end

    it "creates a valid parsed item" do
      item = create(:cross_post, :parsed)
      expect(item).to be_parsed
      expect(item.parsed_content["title"]).to be_present
      expect(item.ai_provider).to be_present
    end

    it "creates a valid failed item" do
      item = create(:cross_post, :failed)
      expect(item).to be_failed
    end

    it "creates a valid douyin item" do
      item = create(:cross_post, :douyin)
      expect(item.source_platform).to eq("douyin")
    end
  end
end
