# Verifies shared media upload, validation, and deduplication behavior.
require "rails_helper"

RSpec.describe MediaLibrary::Uploader do
  let(:business) { create(:business) }

  describe ".call" do
    it "uploads a valid image" do
      result = nil

      expect {
        result = described_class.call(business: business, files: [upload_file(content: "new-image")])
      }.to change(MediaItem, :count).by(1)

      expect(result).to be_success
      expect(result.new_count).to eq(1)
      expect(result.dup_count).to eq(0)
      expect(result.new_items.first.file).to be_attached
    end

    it "deduplicates against existing media in the same business" do
      first = described_class.call(business: business, files: [upload_file(content: "same-image")])

      expect {
        result = described_class.call(business: business, files: [upload_file(content: "same-image")])
        expect(result.new_count).to eq(0)
        expect(result.dup_count).to eq(1)
        expect(result.duplicate_items.first).to eq(first.new_items.first)
      }.not_to change(MediaItem, :count)
    end

    it "deduplicates repeated files within the same upload batch" do
      result = nil

      expect {
        result = described_class.call(
          business: business,
          files: [upload_file(content: "same-batch"), upload_file(content: "same-batch")]
        )
      }.to change(MediaItem, :count).by(1)

      expect(result.new_count).to eq(1)
      expect(result.dup_count).to eq(1)
    end

    it "allows the same file for a different business" do
      other_business = create(:business)
      described_class.call(business: business, files: [upload_file(content: "shared-image")])

      expect {
        described_class.call(business: other_business, files: [upload_file(content: "shared-image")])
      }.to change(MediaItem, :count).by(1)
    end

    it "returns validation errors for invalid file types" do
      result = nil

      expect {
        result = described_class.call(
          business: business,
          files: [upload_file(content: "pdf-data", filename: "menu.pdf", content_type: "application/pdf")]
        )
      }.not_to change(MediaItem, :count)

      expect(result).not_to be_success
      expect(result.errors).to be_present
    end
  end

  def upload_file(content:, filename: "photo.jpg", content_type: "image/jpeg")
    Rack::Test::UploadedFile.new(
      StringIO.new(content),
      content_type,
      true,
      original_filename: filename
    )
  end
end
