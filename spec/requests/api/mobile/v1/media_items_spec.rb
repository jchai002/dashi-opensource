# Verifies the mobile media library API contract and ownership scoping.
require "rails_helper"

RSpec.describe "Api::Mobile::V1 media items", type: :request do
  let(:user) { create(:user, :email_provider, confirmed_at: Time.current) }
  let!(:business) { create(:business, user: user) }
  let(:raw_token) { MobileSession.generate_for!(user: user).last }

  describe "GET /api/mobile/v1/media_items" do
    it "lists media items with pagination" do
      create_list(:media_item, 3, business: business)

      get "/api/mobile/v1/media_items",
        params: { per_page: 2 },
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body["media_items"].length).to eq(2)
      expect(json_body.dig("media_items", 0, "asset", "url")).to be_present
      expect(json_body.dig("pagination", "has_more")).to be true
    end

    it "does not include another business's media" do
      create(:media_item, business: business)
      create(:media_item, business: create(:business))

      get "/api/mobile/v1/media_items",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body["media_items"].length).to eq(1)
    end
  end

  describe "POST /api/mobile/v1/media_items" do
    it "uploads images and returns serialized media items" do
      expect {
        post "/api/mobile/v1/media_items",
          params: { files: [upload_file(content: "mobile-image")] },
          headers: auth_headers(raw_token)
      }.to change(MediaItem, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(json_body.dig("counts", "uploaded")).to eq(1)
      expect(json_body.dig("counts", "duplicates")).to eq(0)
      expect(json_body.dig("media_items", 0, "thumbnail", "url")).to be_present
    end

    it "reports duplicates without creating another media item" do
      post "/api/mobile/v1/media_items",
        params: { files: [upload_file(content: "duplicate-image")] },
        headers: auth_headers(raw_token)

      expect {
        post "/api/mobile/v1/media_items",
          params: { files: [upload_file(content: "duplicate-image")] },
          headers: auth_headers(raw_token)
      }.not_to change(MediaItem, :count)

      expect(response).to have_http_status(:created)
      expect(json_body.dig("counts", "uploaded")).to eq(0)
      expect(json_body.dig("counts", "duplicates")).to eq(1)
      expect(json_body["duplicate_items"].length).to eq(1)
    end

    it "accepts HEIC uploads from iOS photo libraries" do
      expect {
        post "/api/mobile/v1/media_items",
          params: { files: [upload_file(content: "heic-image", filename: "photo.heic", content_type: "image/heic")] },
          headers: auth_headers(raw_token)
      }.to change(MediaItem, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(json_body.dig("media_items", 0, "asset", "content_type")).to eq("image/heic")
    end

    it "returns partial success when a batch contains uploads and skipped files" do
      expect {
        post "/api/mobile/v1/media_items",
          params: {
            files: [
              upload_file(content: "good-image"),
              upload_file(content: "bad", filename: "bad.txt", content_type: "text/plain")
            ]
          },
          headers: auth_headers(raw_token)
      }.to change(MediaItem, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(json_body.dig("counts", "uploaded")).to eq(1)
      expect(json_body["errors"]).to be_present
      expect(json_body).not_to have_key("error")
    end

    it "returns partial success when a batch contains duplicates and skipped files" do
      post "/api/mobile/v1/media_items",
        params: { files: [upload_file(content: "duplicate-image")] },
        headers: auth_headers(raw_token)

      expect {
        post "/api/mobile/v1/media_items",
          params: {
            files: [
              upload_file(content: "duplicate-image"),
              upload_file(content: "bad", filename: "bad.txt", content_type: "text/plain")
            ]
          },
          headers: auth_headers(raw_token)
      }.not_to change(MediaItem, :count)

      expect(response).to have_http_status(:ok)
      expect(json_body.dig("counts", "duplicates")).to eq(1)
      expect(json_body["errors"]).to be_present
      expect(json_body).not_to have_key("error")
    end

    it "rejects invalid file types" do
      expect {
        post "/api/mobile/v1/media_items",
          params: { files: [upload_file(content: "bad", filename: "bad.txt", content_type: "text/plain")] },
          headers: auth_headers(raw_token)
      }.not_to change(MediaItem, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(json_body.dig("error", "code")).to eq("upload_failed")
      expect(json_body["errors"]).to be_present
    end

    it "requires at least one file" do
      post "/api/mobile/v1/media_items",
        params: { files: [] },
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(json_body.dig("error", "code")).to eq("no_files")
    end
  end

  describe "DELETE /api/mobile/v1/media_items/:id" do
    it "deletes owned media items" do
      item = create(:media_item, business: business)

      expect {
        delete "/api/mobile/v1/media_items/#{item.id}",
          headers: auth_headers(raw_token),
          as: :json
      }.to change(MediaItem, :count).by(-1)

      expect(response).to have_http_status(:ok)
      expect(json_body["status"]).to eq("deleted")
    end

    it "does not delete another business's media" do
      item = create(:media_item, business: create(:business))

      delete "/api/mobile/v1/media_items/#{item.id}",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:not_found)
      expect(MediaItem.exists?(item.id)).to be true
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

  def auth_headers(token)
    { "Authorization" => "Bearer #{token}" }
  end

  def json_body
    JSON.parse(response.body)
  end
end
