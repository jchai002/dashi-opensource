require "rails_helper"

RSpec.describe ContentAdaptation, type: :model do
  describe "associations" do
    it { should belong_to(:cross_post) }
    it { should have_one(:business).through(:cross_post) }
  end

  describe "enums" do
    it do
      should define_enum_for(:status).with_values(
        pending: 0,
        adapting: 1,
        ready: 2,
        posted: 3,
        failed: 4
      )
    end
  end

  describe "validations" do
    it { should validate_presence_of(:target_platform) }

    %w[facebook instagram tiktok].each do |platform|
      it "allows #{platform} as target_platform" do
        adaptation = build(:content_adaptation, target_platform: platform)
        expect(adaptation).to be_valid
      end
    end

    it "rejects unsupported target_platform" do
      adaptation = build(:content_adaptation, target_platform: "linkedin")
      expect(adaptation).not_to be_valid
      expect(adaptation.errors[:target_platform]).to include("linkedin is not a supported platform")
    end

    it "enforces one adaptation per platform per item" do
      item = create(:cross_post)
      create(:content_adaptation, cross_post: item, target_platform: "facebook")
      duplicate = build(:content_adaptation, cross_post: item, target_platform: "facebook")
      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:target_platform]).to include("has already been taken")
    end

    it "allows same platform for different items" do
      create(:content_adaptation, target_platform: "facebook")
      other = build(:content_adaptation, target_platform: "facebook")
      expect(other).to be_valid
    end
  end

  describe "#final_text" do
    it "returns owner_edited_text when present" do
      adaptation = build(:content_adaptation, :with_owner_edit)
      expect(adaptation.final_text).to eq(adaptation.owner_edited_text)
    end

    it "returns post_body when no owner edit" do
      adaptation = build(:content_adaptation, :ready)
      expect(adaptation.final_text).to eq(adaptation.post_body)
    end

    it "returns post_body when owner_edited_text is blank" do
      adaptation = build(:content_adaptation, :ready, owner_edited_text: "")
      expect(adaptation.final_text).to eq(adaptation.post_body)
    end
  end

  describe "factory traits" do
    it "creates a valid default adaptation" do
      expect(build(:content_adaptation)).to be_valid
    end

    it "creates a valid ready adaptation" do
      adaptation = create(:content_adaptation, :ready)
      expect(adaptation).to be_ready
      expect(adaptation.post_body).to be_present
      expect(adaptation.ai_provider).to be_present
    end

    it "creates a valid posted adaptation" do
      adaptation = create(:content_adaptation, :posted)
      expect(adaptation).to be_posted
      expect(adaptation.posted_at).to be_present
    end

    it "creates tiktok and instagram adaptations" do
      expect(build(:content_adaptation, :tiktok).target_platform).to eq("tiktok")
      expect(build(:content_adaptation, :instagram).target_platform).to eq("instagram")
    end
  end
end
