# Verifies the mobile generated post API contract and ownership scoping.
require "rails_helper"

RSpec.describe "Api::Mobile::V1 generated posts", type: :request do
  let(:user) { create(:user, :email_provider, confirmed_at: Time.current) }
  let!(:business) { create(:business, user: user) }
  let(:raw_token) { MobileSession.generate_for!(user: user).last }

  before do
    allow(GeneratePostJob).to receive(:perform_later)
  end

  describe "GET /api/mobile/v1/generated_posts" do
    it "lists generated posts with pagination" do
      create_list(:generated_post, 3, :ready, business: business)

      get "/api/mobile/v1/generated_posts",
        params: { per_page: 2 },
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body["generated_posts"].length).to eq(2)
      expect(json_body.dig("pagination", "has_more")).to be true
    end

    it "does not include another business's posts" do
      create(:generated_post, business: business)
      create(:generated_post, business: create(:business))

      get "/api/mobile/v1/generated_posts",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body["generated_posts"].length).to eq(1)
    end
  end

  describe "POST /api/mobile/v1/generated_posts" do
    it "creates a generated post from selected media" do
      media_items = create_list(:media_item, 2, business: business)

      expect {
        post "/api/mobile/v1/generated_posts",
          params: {
            platform: "instagram",
            content_type: "slideshow",
            user_prompt: "Lunch special",
            media_item_ids: media_items.map(&:id)
          },
          headers: auth_headers(raw_token),
          as: :json
      }.to change(GeneratedPost, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(json_body.dig("generated_post", "platform")).to eq("instagram")
      expect(json_body.dig("generated_post", "media_items").length).to eq(2)
      expect(GeneratePostJob).to have_received(:perform_later).with(json_body.dig("generated_post", "id"))
    end

    it "rejects missing owned media" do
      post "/api/mobile/v1/generated_posts",
        params: { platform: "instagram", content_type: "slideshow", media_item_ids: [] },
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(json_body.dig("error", "code")).to eq("validation_failed")
    end

    it "returns a billing-limit error when the content action quota is exhausted" do
      media_items = create_list(:media_item, 2, business: business)
      create_list(:billing_usage_event,
        business.billing_display_limit(:content_action),
        business: business,
        category: "content_action")

      expect {
        post "/api/mobile/v1/generated_posts",
          params: {
            platform: "instagram",
            content_type: "slideshow",
            media_item_ids: media_items.map(&:id)
          },
          headers: auth_headers(raw_token),
          as: :json
      }.not_to change(GeneratedPost, :count)

      expect(response).to have_http_status(:payment_required)
      expect(json_body.dig("error", "code")).to eq("billing_limit_exceeded")
      expect(json_body.dig("error", "category")).to eq("content_action")
    end
  end

  describe "POST /api/mobile/v1/generated_posts/quick_create" do
    it "creates a generated post from library media" do
      create_list(:media_item, 8, business: business)

      expect {
        post "/api/mobile/v1/generated_posts/quick_create",
          params: { platform: "xiaohongshu", content_type: "slideshow" },
          headers: auth_headers(raw_token),
          as: :json
      }.to change(GeneratedPost, :count).by(1)

      expect(response).to have_http_status(:created)
      expect(json_body.dig("generated_post", "media_items").length).to eq(8)
    end

    it "returns a billing-limit error when quick creation is out of quota" do
      create_list(:media_item, 8, business: business)
      create_list(:billing_usage_event,
        business.billing_display_limit(:content_action),
        business: business,
        category: "content_action")

      expect {
        post "/api/mobile/v1/generated_posts/quick_create",
          params: { platform: "xiaohongshu", content_type: "slideshow" },
          headers: auth_headers(raw_token),
          as: :json
      }.not_to change(GeneratedPost, :count)

      expect(response).to have_http_status(:payment_required)
      expect(json_body.dig("error", "code")).to eq("billing_limit_exceeded")
      expect(json_body.dig("error", "category")).to eq("content_action")
    end
  end

  describe "GET /api/mobile/v1/generated_posts/:id" do
    it "returns a single post" do
      post_record = create(:generated_post, :ready, business: business)

      get "/api/mobile/v1/generated_posts/#{post_record.id}",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body.dig("generated_post", "id")).to eq(post_record.id)
    end

    it "does not return another business's post" do
      post_record = create(:generated_post, business: create(:business))

      get "/api/mobile/v1/generated_posts/#{post_record.id}",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "PATCH /api/mobile/v1/generated_posts/:id/update_caption" do
    it "updates caption fields" do
      post_record = create(:generated_post, :ready, business: business, title: "Old", hashtags: %w[old])

      patch "/api/mobile/v1/generated_posts/#{post_record.id}/update_caption",
        params: { title: "New", post_body: "Caption", hashtags: "#fresh #food" },
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body.dig("generated_post", "title")).to eq("New")
      expect(json_body.dig("generated_post", "hashtags")).to eq(%w[fresh food])
    end
  end

  describe "POST /api/mobile/v1/generated_posts/:id/regenerate" do
    it "regenerates ready posts" do
      post_record = create(:generated_post, :ready, business: business)

      post "/api/mobile/v1/generated_posts/#{post_record.id}/regenerate",
        params: { feedback: "More upbeat" },
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body.dig("generated_post", "status")).to eq("analyzing")
      expect(post_record.reload.owner_feedback).to eq("More upbeat")
      expect(GeneratePostJob).to have_received(:perform_later).with(post_record.id)
    end

    it "rejects posts that are not ready" do
      post_record = create(:generated_post, business: business, status: :rendering)

      post "/api/mobile/v1/generated_posts/#{post_record.id}/regenerate",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:conflict)
      expect(json_body.dig("error", "code")).to eq("post_not_ready")
    end
  end

  describe "DELETE /api/mobile/v1/generated_posts/:id" do
    it "deletes owned generated posts" do
      post_record = create(:generated_post, business: business)

      expect {
        delete "/api/mobile/v1/generated_posts/#{post_record.id}",
          headers: auth_headers(raw_token),
          as: :json
      }.to change(GeneratedPost, :count).by(-1)

      expect(response).to have_http_status(:ok)
      expect(json_body["status"]).to eq("deleted")
    end
  end

  describe "GET /api/mobile/v1/generated_posts/:generated_post_id/assets/:blob_id" do
    it "downloads a generated video asset" do
      post_record = create(:generated_post, :ready, business: business)
      post_record.video.attach(
        io: StringIO.new("mp4-data"),
        filename: "post.mp4",
        content_type: "video/mp4"
      )

      get "/api/mobile/v1/generated_posts/#{post_record.id}/assets/#{post_record.video.blob.id}",
        headers: auth_headers(raw_token)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("video/mp4")
      expect(response.headers["Content-Disposition"]).to include("post.mp4")
      expect(response.body).to eq("mp4-data")
    end

    it "downloads a generated photo-post image asset" do
      post_record = create(:generated_post, :ready, business: business)
      post_record.output_images.attach(
        io: StringIO.new("jpg-data"),
        filename: "post.jpg",
        content_type: "image/jpeg"
      )

      get "/api/mobile/v1/generated_posts/#{post_record.id}/assets/#{post_record.output_images.first.blob.id}",
        headers: auth_headers(raw_token)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("image/jpeg")
      expect(response.headers["Content-Disposition"]).to include("post.jpg")
      expect(response.body).to eq("jpg-data")
    end

    it "does not download assets from another business's generated post" do
      post_record = create(:generated_post, :ready, business: create(:business))
      post_record.output_images.attach(
        io: StringIO.new("jpg-data"),
        filename: "other.jpg",
        content_type: "image/jpeg"
      )

      get "/api/mobile/v1/generated_posts/#{post_record.id}/assets/#{post_record.output_images.first.blob.id}",
        headers: auth_headers(raw_token)

      expect(response).to have_http_status(:not_found)
    end

    it "returns JSON 404 for missing assets" do
      post_record = create(:generated_post, :ready, business: business)

      get "/api/mobile/v1/generated_posts/#{post_record.id}/assets/999999",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:not_found)
      expect(json_body.dig("error", "code")).to eq("asset_not_found")
    end
  end

  def auth_headers(token)
    { "Authorization" => "Bearer #{token}" }
  end

  def json_body
    JSON.parse(response.body)
  end
end
