# Verifies owner-editable caption fields are parsed consistently.
require "rails_helper"

RSpec.describe GeneratedPosts::CaptionUpdater do
  it "updates title, caption, and normalized hashtags" do
    post = create(:generated_post, :ready, title: "Old", post_body: "Old body", hashtags: %w[old])

    described_class.call(
      post: post,
      params: { title: "New", post_body: "New body", hashtags: "#fresh, #lunch dinner" }
    )

    post.reload
    expect(post.title).to eq("New")
    expect(post.post_body).to eq("New body")
    expect(post.hashtags).to eq(%w[fresh lunch dinner])
  end

  it "leaves omitted fields unchanged" do
    post = create(:generated_post, :ready, title: "Keep", post_body: "Old body", hashtags: %w[old])

    described_class.call(post: post, params: { post_body: "Updated" })

    post.reload
    expect(post.title).to eq("Keep")
    expect(post.post_body).to eq("Updated")
    expect(post.hashtags).to eq(%w[old])
  end
end
