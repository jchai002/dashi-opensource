# Verifies the mobile JSON serializers expose stable fields and asset URLs.
require "rails_helper"

RSpec.describe "Mobile serializers" do
  let(:url_options) { { host: "example.com", protocol: "https" } }

  describe Mobile::UserSerializer do
    it "serializes owner account fields" do
      user = create(:user, :email_provider, confirmed_at: Time.current)

      payload = described_class.render(user)

      expect(payload).to include(
        id: user.id,
        email: user.email,
        name: user.name,
        avatar_url: user.avatar_url,
        provider: "email",
        confirmed: true,
        has_password: true,
        unconfirmed_email: nil,
        admin: false
      )
      expect(payload[:created_at]).to be_present
    end
  end

  describe Mobile::BusinessSerializer do
    it "serializes business content onboarding state without notification setup" do
      business = create(:business, sms_number: nil, whatsapp_number: nil, telegram_chat_id: nil)

      payload = described_class.render(business)

      expect(payload).to include(
        id: business.id,
        name: business.name,
        owner_name: business.owner_name,
        preferred_language: "en",
        content_onboarding_complete: true,
        knowledge_base_present: true
      )
      expect(payload[:knowledge_base]).to eq(business.knowledge_base)
      expect(payload[:knowledge_base_length]).to eq(business.knowledge_base.length)
    end
  end

  describe Mobile::AssetSerializer do
    it "serializes Active Storage metadata and an absolute URL" do
      media_item = create(:media_item)

      payload = described_class.render(media_item.file.attachment, url_options: url_options)

      expect(payload[:filename]).to end_with(".jpg")
      expect(payload[:content_type]).to eq("image/jpeg")
      expect(payload[:byte_size]).to be_positive
      expect(payload[:kind]).to eq("image")
      expect(payload[:url]).to start_with("https://example.com/rails/active_storage/blobs/")
    end
  end

  describe Mobile::MediaItemSerializer do
    it "serializes media metadata plus asset and thumbnail contracts" do
      media_item = create(:media_item, :analyzed, :used)

      payload = described_class.render(media_item, url_options: url_options)

      expect(payload).to include(
        id: media_item.id,
        media_type: "image",
        source: "upload",
        analyzed: true,
        times_selected: 3,
        times_posted: 1
      )
      expect(payload[:asset][:url]).to start_with("https://example.com/rails/active_storage/blobs/")
      expect(payload[:thumbnail][:url]).to start_with("https://example.com/rails/active_storage/")
    end
  end

  describe Mobile::GeneratedPostSerializer do
    it "serializes post content, selected media, and rendered assets" do
      business = create(:business)
      media_item = create(:media_item, business: business)
      post = create(
        :generated_post,
        business: business,
        status: :ready,
        title: "Lunch special",
        post_body: "A test caption for the video",
        hashtags: %w[food ramen],
        content_spec: { "slides" => [{ "duration_sec" => 3 }] },
        ai_provider: "gemini-2.5-flash",
        ai_cost_cents: 0.003
      )
      create(:post_media_item, generated_post: post, media_item: media_item)
      post.output_images.attach(
        io: StringIO.new("rendered-image"),
        filename: "rendered.jpg",
        content_type: "image/jpeg"
      )

      payload = described_class.render(post, url_options: url_options)

      expect(payload).to include(
        id: post.id,
        platform: "xiaohongshu",
        status: "ready",
        content_type: "slideshow",
        title: "Lunch special",
        post_body: "A test caption for the video"
      )
      expect(payload[:hashtags]).to eq(%w[food ramen])
      expect(payload[:media_items].first[:id]).to eq(media_item.id)
      expect(payload[:assets][:preview_image][:url]).to start_with("https://example.com/rails/active_storage/blobs/")
      expect(payload[:assets][:output_images].first[:url]).to start_with("https://example.com/rails/active_storage/blobs/")
      expect(payload[:assets][:output_images].first[:download_url]).to eq(
        "https://example.com/api/mobile/v1/generated_posts/#{post.id}/assets/#{post.output_images.first.blob_id}"
      )
    end

    it "serializes a lightweight preview image from selected media when rendered output is not attached" do
      business = create(:business)
      media_item = create(:media_item, business: business)
      post = create(:generated_post, :ready, business: business)
      create(:post_media_item, generated_post: post, media_item: media_item)

      payload = described_class.render(post, url_options: url_options, include_media: false)

      expect(payload[:media_items]).to eq([])
      expect(payload[:assets][:preview_image][:kind]).to eq("image")
      expect(payload[:assets][:preview_image][:url]).to start_with("https://example.com/rails/active_storage/")
      expect(payload[:assets][:preview_image][:download_url]).to be_nil
    end
  end

  describe Mobile::AssistantMessageSerializer do
    it "serializes display text and attachment counts for extracted content" do
      message = create(
        :assistant_message,
        :user_message,
        content: "Here is my menu\n\nHere's my uploaded document:\n\nFull menu text"
      )

      payload = described_class.render(message)

      expect(payload).to include(
        id: message.id,
        role: "user",
        display_text: "Here is my menu"
      )
      expect(payload[:attachment_summary]).to eq(document_count: 1, website_count: 0)
    end
  end

  describe Mobile::ProfileSerializer do
    it "serializes the app profile state for users with a business" do
      user = create(:user, :email_provider, confirmed_at: Time.current)
      business = create(:business, user: user)

      payload = described_class.render(user, url_options: url_options)

      expect(payload.dig(:user, :id)).to eq(user.id)
      expect(payload.dig(:business, :id)).to eq(business.id)
      expect(payload[:onboarding]).to include(
        account_complete: true,
        business_created: true,
        content_complete: true,
        next_step: "ready"
      )
      expect(payload.dig(:feature_flags, :direct_publishing)).to be false
    end

    it "shows the create-business step before a business exists" do
      user = create(:user, :email_provider, confirmed_at: Time.current)

      payload = described_class.render(user, url_options: url_options)

      expect(payload[:business]).to be_nil
      expect(payload[:onboarding]).to include(
        business_created: false,
        content_complete: false,
        next_step: "create_business"
      )
    end
  end
end
