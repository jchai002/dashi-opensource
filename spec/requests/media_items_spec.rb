require "rails_helper"

RSpec.describe "MediaItems", type: :request do
  let(:user) { create(:user) }
  let!(:business) { create(:business, user: user) }

  before { sign_in(user) }

  def upload_file(content: "fake-jpeg-data-#{SecureRandom.hex(4)}", filename: "photo.jpg", content_type: "image/jpeg")
    Rack::Test::UploadedFile.new(
      StringIO.new(content),
      content_type,
      true,
      original_filename: filename
    )
  end

  describe "GET /media" do
    it "returns the gallery page" do
      create(:media_item, business: business)
      get media_items_path
      expect(response).to have_http_status(:ok)
    end

    it "shows infinite scroll sentinel when more items exist" do
      create_list(:media_item, MediaItemsController::PER_PAGE + 1, business: business)
      get media_items_path
      expect(response.body).to include("infinite-scroll-target")
    end

    it "hides sentinel when all items fit on one page" do
      create_list(:media_item, 5, business: business)
      get media_items_path
      expect(response.body).not_to include("infinite-scroll-target=\"sentinel\"")
    end

    it "returns only item cards for partial requests" do
      create_list(:media_item, MediaItemsController::PER_PAGE + 1, business: business)
      get media_items_path, params: { page: 2, partial: 1 }
      expect(response.body).to include("media-select-target")
      expect(response.body).not_to include("<html")
    end

    it "returns empty body when page is beyond results" do
      create_list(:media_item, 3, business: business)
      get media_items_path, params: { page: 2, partial: 1 }
      expect(response.body.strip).to eq("")
    end
  end

  describe "POST /media" do
    it "uploads a valid image" do
      file = upload_file
      expect {
        post media_items_path, params: { files: [file] }, headers: { "Accept" => "application/json" }
      }.to change(MediaItem, :count).by(1)
      expect(response).to have_http_status(:ok)
    end

    it "skips duplicate files based on checksum" do
      file1 = upload_file(content: "same-data")
      post media_items_path, params: { files: [file1] }

      file2 = upload_file(content: "same-data")
      expect {
        post media_items_path, params: { files: [file2] }
      }.not_to change(MediaItem, :count)
    end

    it "handles mixed new and duplicate files" do
      existing_data = "existing-data"
      file1 = upload_file(content: existing_data)
      post media_items_path, params: { files: [file1] }

      new_file = upload_file(content: "new-data")
      dup_file = upload_file(content: existing_data)

      expect {
        post media_items_path, params: { files: [new_file, dup_file] }
      }.to change(MediaItem, :count).by(1)
    end

    it "rejects files with invalid content type" do
      file = upload_file(content: "pdf-data", filename: "doc.pdf", content_type: "application/pdf")
      expect {
        post media_items_path, params: { files: [file] }
      }.not_to change(MediaItem, :count)
    end

    it "returns error when no files provided" do
      post media_items_path, params: { files: [] }, headers: { "Accept" => "application/json" }
      expect(response).to have_http_status(:unprocessable_entity)
    end

    context "JSON format" do
      it "returns item data for valid uploads" do
        file = upload_file
        post media_items_path, params: { files: [file] }, headers: { "Accept" => "application/json" }
        expect(response).to have_http_status(:ok)
        json = response.parsed_body
        expect(json["items"]).to be_present
        expect(json["new_count"]).to eq(1)
        expect(json["dup_count"]).to eq(0)
      end

      it "returns errors for invalid files" do
        file = upload_file(content: "bad", filename: "bad.exe", content_type: "application/octet-stream")
        post media_items_path, params: { files: [file] }, headers: { "Accept" => "application/json" }
        expect(response).to have_http_status(:unprocessable_entity)
        json = response.parsed_body
        expect(json["errors"]).to be_present
      end
    end
  end

  describe "DELETE /media/:id" do
    it "deletes the media item" do
      item = create(:media_item, business: business)
      expect {
        delete media_item_path(item)
      }.to change(MediaItem, :count).by(-1)
      expect(response).to redirect_to(media_items_path)
    end

    it "cannot delete another business's items" do
      other_business = create(:business)
      item = create(:media_item, business: other_business)
      delete media_item_path(item)
      # ApplicationController rescues RecordNotFound and redirects to after_login_path
      expect(response).to have_http_status(:redirect)
      expect(MediaItem.exists?(item.id)).to be true
    end
  end

  describe "DELETE /media/bulk_destroy" do
    it "deletes multiple items" do
      items = create_list(:media_item, 3, business: business)
      expect {
        delete bulk_destroy_media_items_path, params: { ids: items.map(&:id) }
      }.to change(MediaItem, :count).by(-3)
    end

    it "only deletes items belonging to current business" do
      own_item = create(:media_item, business: business)
      other_item = create(:media_item, business: create(:business))
      delete bulk_destroy_media_items_path, params: { ids: [own_item.id, other_item.id] }
      expect(MediaItem.exists?(own_item.id)).to be false
      expect(MediaItem.exists?(other_item.id)).to be true
    end

    it "redirects with alert when no ids provided" do
      delete bulk_destroy_media_items_path, params: { ids: [] }
      expect(response).to redirect_to(media_items_path)
    end
  end
end
