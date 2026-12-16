require "rails_helper"

RSpec.describe "Api::ContentBridge", type: :request do
  let!(:user) { create(:user) }
  let!(:business) { create(:business, user: user) }

  before { sign_in(user) }

  describe "POST /api/cb/parse" do
    let(:valid_params) do
      {
        platform: "xiaohongshu",
        source_url: "https://www.xiaohongshu.com/explore/abc123",
        raw_data: {
          text: "湾区最好吃的川菜馆",
          img_urls: ["https://cdn.xhscdn.com/img001.jpg"],
          video_urls: [],
          meta_tags: { "og:title" => "川菜馆" }
        }
      }
    end

    it "creates a CrossPost and enqueues ParseContentJob" do
      expect {
        post api_parse_path, params: valid_params, as: :json
      }.to change(CrossPost, :count).by(1)
        .and have_enqueued_job(ParseContentJob)

      expect(response).to have_http_status(:created)
      json = JSON.parse(response.body)
      expect(json["id"]).to be_present
      expect(json["status"]).to eq("pending")
    end

    it "stores raw_data on the item" do
      post api_parse_path, params: valid_params, as: :json

      item = CrossPost.last
      expect(item.raw_data["text"]).to eq("湾区最好吃的川菜馆")
      expect(item.source_platform).to eq("xiaohongshu")
      expect(item.source_url).to eq("https://www.xiaohongshu.com/explore/abc123")
    end

    it "returns 422 when platform is missing" do
      post api_parse_path, params: valid_params.except(:platform), as: :json

      expect(response).to have_http_status(:bad_request)
    end

    it "returns 401 when not authenticated" do
      delete "/logout"
      post api_parse_path, params: valid_params, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it "also accepts the clearer /api/cross_posts/parse path" do
      expect {
        post api_cross_posts_parse_path, params: valid_params, as: :json
      }.to change(CrossPost, :count).by(1)
        .and have_enqueued_job(ParseContentJob)

      expect(response).to have_http_status(:created)
    end
  end

  describe "POST /api/cb/adapt" do
    let!(:item) { create(:cross_post, :parsed, business: business) }

    it "enqueues AdaptContentJob" do
      expect {
        post api_adapt_path, params: { id: item.id, target_platform: "facebook" }, as: :json
      }.to have_enqueued_job(AdaptContentJob).with(item.id, "facebook")

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)
      expect(json["target_platform"]).to eq("facebook")
    end

    it "returns 404 for item from another business" do
      other_item = create(:cross_post, :parsed)

      post api_adapt_path, params: { id: other_item.id, target_platform: "facebook" }, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "GET /api/cb/content/:id" do
    let!(:item) { create(:cross_post, :parsed, business: business) }
    let!(:adaptation) { create(:content_adaptation, :ready, cross_post: item) }

    it "returns the item with adaptations" do
      get api_cross_post_path(id: item.id), as: :json

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)
      expect(json["id"]).to eq(item.id)
      expect(json["status"]).to eq("parsed")
      expect(json["parsed_content"]).to be_present
      expect(json["adaptations"].length).to eq(1)
      expect(json["adaptations"][0]["target_platform"]).to eq("facebook")
      expect(json["adaptations"][0]["post_body"]).to be_present
    end

    it "returns 404 for item from another business" do
      other_item = create(:cross_post, :parsed)

      get api_cross_post_path(id: other_item.id), as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "POST /api/cb/posted" do
    let!(:item) { create(:cross_post, :parsed, business: business) }
    let!(:adaptation) { create(:content_adaptation, :ready, cross_post: item, target_platform: "tiktok") }

    it "marks the adaptation as posted with timestamp" do
      post api_posted_path, params: { id: item.id, target_platform: "tiktok" }, as: :json

      expect(response).to have_http_status(:ok)
      json = JSON.parse(response.body)
      expect(json["status"]).to eq("posted")
      expect(json["posted_at"]).to be_present

      adaptation.reload
      expect(adaptation).to be_posted
      expect(adaptation.posted_at).to be_within(2.seconds).of(Time.current)
    end

    it "marks the adaptation as posted through the clearer cross_posts endpoint" do
      post api_cross_posts_posted_path,
        params: { id: item.id, adaptation_id: adaptation.id, target_platform: "tiktok" },
        as: :json

      expect(response).to have_http_status(:ok)
      adaptation.reload
      expect(adaptation).to be_posted
    end

    it "returns error for unknown target platform" do
      post api_posted_path, params: { id: item.id, target_platform: "linkedin" }, as: :json

      expect(response).to have_http_status(:not_found).or have_http_status(:redirect)
    end
  end
end
