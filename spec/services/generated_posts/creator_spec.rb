# Verifies explicit generated post creation from selected media.
require "rails_helper"

RSpec.describe GeneratedPosts::Creator do
  let(:business) { create(:business) }
  let!(:media_items) { create_list(:media_item, 3, business: business) }

  before do
    allow(GeneratePostJob).to receive(:perform_later)
  end

  it "creates a post, preserves media order, increments media usage, and enqueues generation" do
    ids = [media_items.second.id, media_items.first.id]

    result = described_class.call(
      business: business,
      attributes: { platform: "instagram", content_type: "slideshow", user_prompt: "Lunch promo" },
      media_item_ids: ids
    )

    expect(result).to be_success
    expect(result.post).to be_persisted
    expect(result.post.platform).to eq("instagram")
    expect(result.post.post_media_items.order(:position).pluck(:media_item_id)).to eq(ids)
    expect(media_items.second.reload.times_selected).to eq(1)
    expect(media_items.first.reload.times_selected).to eq(1)
    expect(GeneratePostJob).to have_received(:perform_later).with(result.post.id)
  end

  it "rejects media that does not belong to the business" do
    other_media = create(:media_item)

    result = described_class.call(
      business: business,
      attributes: { platform: "instagram", content_type: "slideshow" },
      media_item_ids: [other_media.id]
    )

    expect(result).not_to be_success
    expect(result.errors).to include(I18n.t("generated_posts.errors.photos_required"))
    expect(GeneratePostJob).not_to have_received(:perform_later)
  end

  it "rejects TikTok photo posts" do
    result = described_class.call(
      business: business,
      attributes: { platform: "tiktok", content_type: "photo_post" },
      media_item_ids: [media_items.first.id]
    )

    expect(result).not_to be_success
    expect(result.errors).to include(I18n.t("generated_posts.errors.tiktok_no_photo_post"))
  end
end
