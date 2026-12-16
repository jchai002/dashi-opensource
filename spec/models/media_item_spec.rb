require "rails_helper"

RSpec.describe MediaItem, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:business) }
    it { is_expected.to have_one_attached(:file) }
  end

  describe "enums" do
    it { is_expected.to define_enum_for(:media_type).with_values(image: 0) }
    it { is_expected.to define_enum_for(:source).with_values(upload: 0, platform_import: 1).with_prefix(true) }
  end

  describe "file validations" do
    let(:business) { create(:business) }

    it "accepts valid image content types" do
      %w[image/jpeg image/png image/webp image/gif image/heic image/heif].each do |type|
        item = build(:media_item, business: business)
        item.file.attach(io: StringIO.new("data"), filename: "photo.jpg", content_type: type)
        item.checksum = SecureRandom.base64(16)
        expect(item).to be_valid, "Expected #{type} to be valid"
      end
    end

    it "rejects non-image content types" do
      item = build(:media_item, business: business)
      item.file.attach(io: StringIO.new("data"), filename: "file.pdf", content_type: "application/pdf")
      item.checksum = SecureRandom.base64(16)
      expect(item).not_to be_valid
      expect(item.errors[:file]).to be_present
    end

    it "rejects files exceeding MAX_FILE_SIZE" do
      item = build(:media_item, business: business)
      item.file.attach(io: StringIO.new("x"), filename: "big.jpg", content_type: "image/jpeg")
      allow(item.file.blob).to receive(:byte_size).and_return(11.megabytes)
      item.checksum = SecureRandom.base64(16)
      expect(item).not_to be_valid
      expect(item.errors[:file]).to be_present
    end
  end

  describe "#thumbnail" do
    let(:business) { create(:business) }

    it "falls back to the original attachment when variant processing is unavailable" do
      item = build(:media_item, business: business)
      item.file.attach(io: StringIO.new("data"), filename: "photo.jpg", content_type: "image/jpeg")
      allow(described_class).to receive(:variant_processing_available?).and_return(false)

      expect(item.thumbnail).to eq(item.file)
    end

    it "uses the original attachment for HEIC and HEIF files" do
      item = build(:media_item, business: business)
      item.file.attach(io: StringIO.new("data"), filename: "photo.heic", content_type: "image/heic")
      allow(described_class).to receive(:variant_processing_available?).and_return(true)

      expect(item.thumbnail).to eq(item.file)
    end
  end

  describe "checksum dedup" do
    let(:business) { create(:business) }

    it "enforces unique checksum per business at DB level" do
      item1 = create(:media_item, business: business)
      item2 = create(:media_item, business: business)

      expect {
        item2.update_column(:checksum, item1.checksum)
      }.to raise_error(ActiveRecord::RecordNotUnique)
    end
  end

  describe "scopes" do
    let(:business) { create(:business) }

    it ".unposted returns items with zero posts" do
      unposted = create(:media_item, business: business, times_posted: 0)
      _posted = create(:media_item, business: business, times_posted: 2)
      expect(described_class.unposted).to contain_exactly(unposted)
    end

    it ".analyzed returns items with analyzed_at set" do
      analyzed = create(:media_item, :analyzed, business: business)
      _unanalyzed = create(:media_item, business: business)
      expect(described_class.analyzed).to contain_exactly(analyzed)
    end

    it ".unposted_on returns items never posted to a specific platform" do
      fresh = create(:media_item, business: business, platform_post_counts: {})
      _used = create(:media_item, business: business, platform_post_counts: { "instagram" => 1 })
      expect(described_class.unposted_on("instagram")).to contain_exactly(fresh)
    end
  end

  describe "#analyzed?" do
    it "returns true when analyzed_at is set" do
      item = build(:media_item, analyzed_at: Time.current)
      expect(item).to be_analyzed
    end

    it "returns false when analyzed_at is nil" do
      item = build(:media_item, analyzed_at: nil)
      expect(item).not_to be_analyzed
    end
  end
end
