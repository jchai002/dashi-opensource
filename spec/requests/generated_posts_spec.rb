# Covers generated post dashboard actions, ownership, and generation retries.
require "rails_helper"

RSpec.describe "GeneratedPosts", type: :request do
  let(:user) { create(:user) }
  let!(:business) { create(:business, user: user) }

  before { sign_in(user) }

  def attach_media_to_post(post, media_items)
    media_items.each_with_index do |media_item, index|
      create(:post_media_item, generated_post: post, media_item: media_item, position: index)
    end
  end

  describe "GET /posts/:id" do
    it "offers Retry on the failed post detail page" do
      post_record = create(:generated_post, :failed, business: business)

      get generated_post_path(post_record)

      form = Nokogiri::HTML(response.body).at_css("form[action='#{regenerate_generated_post_path(post_record)}']")
      expect(response).to have_http_status(:ok)
      expect(form).to be_present
      expect(form.at_css("button").text.strip).to eq(I18n.t("common.retry"))
    end

    it "targets the top-level page for direct publishing so the refresh fallback can attach" do
      create(:platform_connection, :instagram, business: business)
      post = create(:generated_post, :instagram, business: business, status: :ready)

      get generated_post_path(post)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(%(action="/posts/#{post.id}/publish"))
      expect(response.body).to include(%(data-turbo-frame="_top"))
    end

    it "renders inline edit controls for ready generated text" do
      post = create(:generated_post, business: business, status: :ready, title: "Generated title",
        post_body: "Generated caption", hashtags: %w[food])
      post.output_images.attach(
        io: StringIO.new("fake image"),
        filename: "generated.png",
        content_type: "image/png"
      )

      get generated_post_path(post)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("exclusive-details#showEdit")
      expect(response.body).to include("Generated title")
      expect(response.body).to include("Generated caption")
      expect(response.body).to include(%(data-exclusive-details-target="view"))
      expect(response.body).to include("Press and hold an image")
      expect(response.body).to include("hidden sm:flex")
      expect(response.body).to include("Copy title")
      expect(response.body).to include("Copy post body")
      expect(response.body).to include("sm:hidden")
      expect(response.body).to include("hidden sm:block")
      expect(response.body).not_to include("Copy Caption")
    end

    it "renders a mobile share action for generated videos" do
      post = create(:generated_post, business: business, status: :ready, title: "Video title")
      post.video.attach(
        io: StringIO.new("fake video"),
        filename: "generated.mp4",
        content_type: "video/mp4"
      )

      get generated_post_path(post)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Share / Save video")
      expect(response.body).to include("Use the share sheet")
      expect(response.body).to include(%(data-controller="share-file"))
      expect(response.body).to include(%(/rails/active_storage/blobs/proxy/))
      expect(response.body).to include(%(data-share-file-filename-value="generated.mp4"))
      expect(response.body).to include("hidden sm:inline-flex")
    end
  end

  describe "GET /posts/:id/show_content" do
    it "renders the show content frame with refresh fallback data while in progress" do
      post = create(:generated_post, business: business, status: :rendering)

      get show_content_generated_post_path(post)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(%(id="show_content_generated_post_#{post.id}"))
      expect(response.body).to include(%(data-controller="generated-post-refresh"))
      expect(response.body).to include(show_content_generated_post_path(post))
    end

    it "renders the refresh fallback while direct publishing is in progress" do
      post = create(:generated_post, business: business, status: :ready, publishing: true)

      get show_content_generated_post_path(post)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(%(id="show_content_generated_post_#{post.id}"))
      expect(response.body).to include(%(data-controller="generated-post-refresh"))
      expect(response.body).to include(show_content_generated_post_path(post))
    end
  end

  describe "POST /posts/:id/regenerate" do
    it "restarts a failed post using its selected media and original feedback" do
      post_record = create(:generated_post, :failed, business: business, owner_feedback: "Keep it short")
      media_item = create(:media_item, business: business)
      attach_media_to_post(post_record, [media_item])

      expect {
        post regenerate_generated_post_path(post_record)
      }.to have_enqueued_job(GeneratePostJob).with(post_record.id)

      expect(response).to redirect_to(generated_post_path(post_record))
      expect(post_record.reload).to be_analyzing
      expect(post_record.owner_feedback).to eq("Keep it short")
      expect(post_record.media_items).to contain_exactly(media_item)
    end

    it "still regenerates ready posts with new feedback" do
      post_record = create(:generated_post, :ready, business: business)

      expect {
        post regenerate_generated_post_path(post_record), params: { feedback: "Make it warmer" }
      }.to have_enqueued_job(GeneratePostJob).with(post_record.id)

      expect(post_record.reload).to be_analyzing
      expect(post_record.owner_feedback).to eq("Make it warmer")
    end

    it "does not enqueue another job while generation is in progress" do
      post_record = create(:generated_post, business: business, status: :rendering)

      expect {
        post regenerate_generated_post_path(post_record)
      }.not_to have_enqueued_job(GeneratePostJob)

      expect(post_record.reload).to be_rendering
    end

    it "does not retry another business's post" do
      other_post = create(:generated_post, :failed)

      expect {
        post regenerate_generated_post_path(other_post)
      }.not_to have_enqueued_job(GeneratePostJob)

      expect(response).to have_http_status(:redirect)
      expect(flash[:alert]).to eq(I18n.t("flash.not_found"))
      expect(other_post.reload).to be_failed
    end

    it "keeps the failed post intact when the generation limit is reached" do
      post_record = create(:generated_post, :failed, business: business)
      create_list(:billing_usage_event, business.billing_display_limit(:content_action),
        business: business, category: "content_action")

      expect {
        post regenerate_generated_post_path(post_record)
      }.not_to have_enqueued_job(GeneratePostJob)

      expect(post_record.reload).to be_failed
    end
  end

  describe "POST /posts/:id/mark_posted" do
    it "manually marks the generated post as posted" do
      post_record = create(:generated_post, business: business, status: :ready, publishing: true)

      post mark_posted_generated_post_path(post_record)

      expect(response).to redirect_to(generated_post_path(post_record))
      post_record.reload
      expect(post_record).to be_posted
      expect(post_record.posted_at).to be_present
      expect(post_record.publish_method).to eq("browser")
      expect(post_record.publishing).to be(false)
    end

    it "is harmless when auto-detect already marked the post as posted" do
      posted_at = 1.hour.ago
      post_record = create(:generated_post,
        business: business,
        status: :posted,
        posted_at: posted_at,
        publish_method: "browser")

      post mark_posted_generated_post_path(post_record)

      expect(response).to redirect_to(generated_post_path(post_record))
      post_record.reload
      expect(post_record).to be_posted
      expect(post_record.posted_at).to be_within(1.second).of(posted_at)
      expect(post_record.publish_method).to eq("browser")
    end
  end

  describe "POST /api/generated_posts/:id/posted" do
    it "marks the generated post as posted by browser extension" do
      post_record = create(:generated_post, business: business, status: :ready, publishing: true)

      post posted_api_generated_post_path(post_record), as: :json

      expect(response).to have_http_status(:ok)
      post_record.reload
      expect(post_record).to be_posted
      expect(post_record.posted_at).to be_present
      expect(post_record.publish_method).to eq("browser")
      expect(post_record.publishing).to be(false)
    end

    it "does not allow marking another business's generated post as posted" do
      other_post = create(:generated_post, status: :ready)

      post posted_api_generated_post_path(other_post), as: :json

      expect(response).to have_http_status(:not_found)
      expect(other_post.reload).to be_ready
    end
  end

  describe "PATCH /posts/:id/update_caption" do
    it "updates the title without changing the caption" do
      post = create(:generated_post, business: business, status: :ready, title: "Old title",
        post_body: "Old caption", hashtags: %w[old])

      patch update_caption_generated_post_path(post), params: { title: "Better title" }

      expect(response).to redirect_to(generated_post_path(post))
      post.reload
      expect(post.title).to eq("Better title")
      expect(post.post_body).to eq("Old caption")
      expect(post.hashtags).to eq(%w[old])
    end

    it "updates the caption and hashtags without changing the title" do
      post = create(:generated_post, business: business, status: :ready, title: "Keep title",
        post_body: "Old caption", hashtags: %w[old])

      patch update_caption_generated_post_path(post),
        params: { post_body: "Updated caption", hashtags: "#new #tag" }

      expect(response).to redirect_to(generated_post_path(post))
      post.reload
      expect(post.title).to eq("Keep title")
      expect(post.post_body).to eq("Updated caption")
      expect(post.hashtags).to eq(%w[new tag])
    end
  end

  describe "POST /posts" do
    let!(:media_items) { create_list(:media_item, 6, business: business) }

    it "allows intentionally reusing the same media when selected manually" do
      existing = create(:generated_post, business: business, platform: "instagram", status: :ready)
      attach_media_to_post(existing, media_items)

      expect {
        post generated_posts_path, params: {
          generated_post: {
            platform: "instagram",
            content_type: "slideshow",
            media_item_ids: media_items.map(&:id)
          }
        }
      }.to change { GeneratedPost.where(business: business).count }.by(1)

      new_post = GeneratedPost.where(business: business, platform: "instagram").order(:created_at).last
      expect(response).to redirect_to(generated_post_path(new_post))
    end

    it "allows the same media on a different platform" do
      existing = create(:generated_post, business: business, platform: "instagram", status: :ready)
      attach_media_to_post(existing, media_items)

      expect {
        post generated_posts_path, params: {
          generated_post: {
            platform: "facebook",
            content_type: "slideshow",
            media_item_ids: media_items.map(&:id)
          }
        }
      }.to change { GeneratedPost.where(business: business).count }.by(1)

      new_post = GeneratedPost.where(business: business, platform: "facebook").last
      expect(response).to redirect_to(generated_post_path(new_post))
    end
  end

  describe "POST /posts/quick_create" do
    it "renders the billing upsell modal when the content action limit is reached" do
      create_list(:media_item, 8, business: business)
      create_list(:billing_usage_event,
        business.billing_display_limit(:content_action),
        business: business,
        category: "content_action")

      expect {
        post quick_create_generated_posts_path,
          params: { platform: "xiaohongshu", content_type: "slideshow" },
          headers: { "ACCEPT" => "text/vnd.turbo-stream.html" }
      }.not_to change { GeneratedPost.where(business: business).count }

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(response.body).to include(%(target="modal_root"))
      expect(response.body).to include("You have used all 5 free post creations")
      expect(response.body).to include("100 AI post creations and cross-post actions per month")
      expect(response.body).to include(%(action="/billing/checkout"))
      expect(response.body).to include(%(data-turbo="false"))
    end

    it "prefers media that was not used recently on the same platform" do
      used_media = create_list(:media_item, 8, business: business)
      fresh_media = create_list(:media_item, 8, business: business)
      existing = create(:generated_post, business: business, platform: "xiaohongshu", status: :ready)
      attach_media_to_post(existing, used_media)

      post quick_create_generated_posts_path, params: {
        platform: "xiaohongshu",
        content_type: "slideshow"
      }

      new_post = GeneratedPost.where(business: business, platform: "xiaohongshu").order(:created_at).last
      selected_ids = new_post.post_media_items.order(:position).pluck(:media_item_id)
      expect(selected_ids & used_media.map(&:id)).to be_empty
      expect(selected_ids).to match_array(fresh_media.map(&:id))
    end

    it "creates a new post when only reused media is available" do
      media_items = create_list(:media_item, 6, business: business)
      existing = create(:generated_post, :photo_post, business: business, platform: "xiaohongshu", status: :ready)
      attach_media_to_post(existing, media_items)

      expect {
        post quick_create_generated_posts_path, params: {
          platform: "xiaohongshu",
          content_type: "photo_post"
        }
      }.to change { GeneratedPost.where(business: business).count }.by(1)

      new_post = GeneratedPost.where(business: business, platform: "xiaohongshu").order(:created_at).last
      expect(response).to redirect_to(generated_post_path(new_post))
      expect(new_post).to be_photo_post
    end

    it "does not treat recent slideshow media as used for quick photo posts" do
      video_media = create_list(:media_item, 6, business: business)
      existing = create(:generated_post, business: business, platform: "xiaohongshu", content_type: :slideshow, status: :ready)
      attach_media_to_post(existing, video_media)

      post quick_create_generated_posts_path, params: {
        platform: "xiaohongshu",
        content_type: "photo_post"
      }

      new_post = GeneratedPost.where(business: business, platform: "xiaohongshu").order(:created_at).last
      selected_ids = new_post.post_media_items.order(:position).pluck(:media_item_id)
      expect(response).to redirect_to(generated_post_path(new_post))
      expect(new_post).to be_photo_post
      expect(selected_ids).to match_array(video_media.map(&:id))
    end
  end

  describe "POST /posts/:id/generate_for_platform" do
    it "creates a new post even when the target platform already has similar media" do
      media_items = create_list(:media_item, 6, business: business)
      source = create(:generated_post, business: business, platform: "xiaohongshu", status: :ready)
      existing = create(:generated_post, business: business, platform: "instagram", status: :ready)
      attach_media_to_post(source, media_items)
      attach_media_to_post(existing, media_items)

      expect {
        post generate_for_platform_generated_post_path(source), params: { platform: "instagram" }
      }.to change { GeneratedPost.where(business: business).count }.by(1)

      new_post = GeneratedPost.where(business: business, platform: "instagram").order(:created_at).last
      expect(response).to redirect_to(generated_post_path(new_post))
    end
  end
end
