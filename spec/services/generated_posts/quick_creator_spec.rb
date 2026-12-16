# Verifies auto-selected generated post creation from the media library.
require "rails_helper"

RSpec.describe GeneratedPosts::QuickCreator do
  let(:business) { create(:business) }

  before do
    allow(GeneratePostJob).to receive(:perform_later)
  end

  def attach_media_to_post(post, media_items)
    media_items.each_with_index do |media_item, index|
      create(:post_media_item, generated_post: post, media_item: media_item, position: index)
    end
  end

  it "prefers media not recently used for the same platform and content type" do
    used_media = create_list(:media_item, 8, business: business)
    fresh_media = create_list(:media_item, 8, business: business)
    existing = create(:generated_post, business: business, platform: "instagram", content_type: :slideshow, status: :ready)
    attach_media_to_post(existing, used_media)

    result = described_class.call(business: business, platform: "instagram", content_type: "slideshow")

    expect(result).to be_success
    expect(result.post.post_media_items.order(:position).pluck(:media_item_id)).to match_array(fresh_media.map(&:id))
    expect(GeneratePostJob).to have_received(:perform_later).with(result.post.id)
  end

  it "creates a photo post with a smaller media selection" do
    media_items = create_list(:media_item, 8, business: business)

    result = described_class.call(business: business, platform: "xiaohongshu", content_type: "photo_post")

    expect(result).to be_success
    expect(result.post).to be_photo_post
    expect(result.post.media_items.count).to eq(6)
    expect(result.post.media_item_ids).to all(be_in(media_items.map(&:id)))
  end

  it "returns an error when the media library is empty" do
    result = described_class.call(business: business, platform: "instagram", content_type: "slideshow")

    expect(result).not_to be_success
    expect(result.errors).to include(I18n.t("generated_posts.errors.no_media"))
  end
end
