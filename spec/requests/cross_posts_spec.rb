require "rails_helper"

RSpec.describe "CrossPosts", type: :request do
  let!(:user) { create(:user) }
  let!(:business) { create(:business, user: user) }

  before { sign_in(user) }

  describe "GET /cross-posts" do
    it "lists items for the current business" do
      item = create(:cross_post, :parsed, business: business)
      other_item = create(:cross_post, :parsed,
        parsed_content: { "title" => "Other Biz Post", "body" => "nope" })

      get cross_posts_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(item.parsed_content["title"])
      expect(response.body).not_to include("Other Biz Post")
    end

    it "shows status badges" do
      create(:cross_post, business: business, source_platform: "xiaohongshu")

      get cross_posts_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Processing Xiaohongshu content")
      expect(response.body).to include("Xiaohongshu")
    end

    it "shows adaptation platforms" do
      item = create(:cross_post, :parsed, business: business)
      create(:content_adaptation, :ready, cross_post: item, target_platform: "facebook")

      get cross_posts_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Facebook")
    end

    it "shows empty state when no items" do
      get cross_posts_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("No content imported yet")
    end

    it "redirects when not authenticated" do
      delete logout_path
      get cross_posts_path

      expect(response).to redirect_to(login_path)
    end
  end

  describe "GET /cross-posts/:id" do
    let!(:item) { create(:cross_post, :parsed, business: business) }

    it "shows item details" do
      get cross_post_path(item)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(item.parsed_content["title"])
      expect(response.body).to include(item.parsed_content["body"])
      expect(response.body).to include(item.source_platform.capitalize)
    end

    it "shows adaptations" do
      adaptation = create(:content_adaptation, :ready, cross_post: item, target_platform: "facebook")

      get cross_post_path(item)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(adaptation.post_body)
    end

    it "shows hashtags" do
      item.update!(parsed_content: item.parsed_content.merge("hashtags" => ["food", "bayarea"]))

      get cross_post_path(item)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("food")
      expect(response.body).to include("bayarea")
    end

    it "scopes items to the current business" do
      other_item = create(:cross_post, :parsed)

      # RecordNotFound is rescued by ApplicationController which redirects
      get cross_post_path(other_item)
      expect(response).to have_http_status(:not_found).or have_http_status(:redirect)
    rescue ActiveRecord::RecordNotFound
      # Also acceptable — depends on test config
    end

    it "redirects when not authenticated" do
      delete logout_path
      get cross_post_path(item)

      expect(response).to redirect_to(login_path)
    end
  end

  describe "POST /cross-posts/:id/adapt" do
    let!(:item) { create(:cross_post, :parsed, business: business) }

    it "enqueues AdaptContentJob and redirects" do
      expect {
        post adapt_cross_post_path(item), params: { target_platform: "facebook" }
      }.to have_enqueued_job(AdaptContentJob).with(item.id, "facebook")

      expect(response).to redirect_to(cross_post_path(item))
      follow_redirect!
      expect(response.body).to include("Adapting for Facebook")
    end

    it "renders the billing upsell modal when the content action limit is reached" do
      create_list(:billing_usage_event,
        business.billing_display_limit(:content_action),
        business: business,
        category: "content_action")

      expect {
        post adapt_cross_post_path(item),
          params: { target_platform: "facebook" },
          headers: { "ACCEPT" => "text/vnd.turbo-stream.html" }
      }.not_to have_enqueued_job(AdaptContentJob)

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(response.body).to include(%(target="modal_root"))
      expect(response.body).to include("You have used all 5 free post creations")
      expect(response.body).to include(%(action="/billing/checkout"))
    end
  end

  describe "POST /cross-posts/:id/mark_posted" do
    let!(:item) { create(:cross_post, :parsed, business: business) }
    let!(:adaptation) { create(:content_adaptation, :ready, cross_post: item, target_platform: "tiktok") }

    it "manually marks the adaptation as posted" do
      post mark_posted_cross_post_path(item, adaptation_id: adaptation.id)

      expect(response).to redirect_to(cross_post_path(item))
      adaptation.reload
      expect(adaptation).to be_posted
      expect(adaptation.posted_at).to be_present
      expect(adaptation.publish_method).to eq("browser")
      expect(adaptation.publishing).to be(false)
    end

    it "is harmless when auto-detect already marked the adaptation as posted" do
      posted_at = 1.hour.ago
      adaptation.update!(status: :posted, posted_at: posted_at, publish_method: "browser")

      post mark_posted_cross_post_path(item, adaptation_id: adaptation.id)

      expect(response).to redirect_to(cross_post_path(item))
      adaptation.reload
      expect(adaptation).to be_posted
      expect(adaptation.posted_at).to be_within(1.second).of(posted_at)
      expect(adaptation.publish_method).to eq("browser")
    end
  end

  describe "PATCH /cross-posts/:id/update_adaptation" do
    let!(:item) { create(:cross_post, :parsed, business: business) }
    let!(:adaptation) { create(:content_adaptation, :ready, cross_post: item, target_platform: "tiktok") }

    it "saves owner edited text and redirects" do
      patch update_adaptation_cross_post_path(item),
        params: { adaptation_id: adaptation.id, owner_edited_text: "My custom edit" }

      expect(response).to redirect_to(cross_post_path(item))
      adaptation.reload
      expect(adaptation.owner_edited_text).to eq("My custom edit")
    end
  end
end
