# Verifies Instagram publishing waits for media containers before final publish.
require "rails_helper"

RSpec.describe Outbound::InstagramPublishAdapter do
  it "waits for carousel child and parent containers before publishing" do
    business = create(:business, :with_instagram)
    cross_post = create(:cross_post, :parsed, business: business, post_type: :image)
    adaptation = create(:content_adaptation, :ready, :instagram, cross_post: cross_post)
    2.times do |index|
      cross_post.media.attach(
        io: StringIO.new("image #{index}"),
        filename: "cross_post_#{index}.jpg",
        content_type: "image/jpeg"
      )
    end

    ig_user_id = business.instagram_connection.platform_asset_id
    calls = []

    stub_request(:post, "https://graph.instagram.com/v22.0/#{ig_user_id}/media")
      .to_return(
        { status: 200, body: { id: "child_1" }.to_json, headers: { "Content-Type" => "application/json" } },
        { status: 200, body: { id: "child_2" }.to_json, headers: { "Content-Type" => "application/json" } },
        { status: 200, body: { id: "carousel_1" }.to_json, headers: { "Content-Type" => "application/json" } }
      )

    %w[child_1 child_2 carousel_1].each do |container_id|
      stub_request(:get, "https://graph.instagram.com/v22.0/#{container_id}")
        .with(query: { "fields" => "status_code" })
        .to_return do
          calls << [ :status, container_id ]
          { status: 200, body: { status_code: "FINISHED" }.to_json, headers: { "Content-Type" => "application/json" } }
        end
    end

    stub_request(:post, "https://graph.instagram.com/v22.0/#{ig_user_id}/media_publish")
      .to_return do |request|
        calls << [ :publish, Rack::Utils.parse_nested_query(request.body)["creation_id"] ]
        { status: 200, body: { id: "ig_media_1" }.to_json, headers: { "Content-Type" => "application/json" } }
      end

    stub_request(:get, "https://graph.instagram.com/v22.0/ig_media_1")
      .with(query: { "fields" => "id,shortcode,permalink" })
      .to_return(
        status: 200,
        body: { id: "ig_media_1", shortcode: "abc123", permalink: "https://www.instagram.com/p/abc123/" }.to_json,
        headers: { "Content-Type" => "application/json" }
      )

    result = described_class.new.publish(adaptation)

    expect(calls).to eq([
      [ :status, "child_1" ],
      [ :status, "child_2" ],
      [ :status, "carousel_1" ],
      [ :publish, "carousel_1" ]
    ])
    expect(result).to eq(
      post_id: "ig_media_1",
      post_url: "https://www.instagram.com/p/abc123/"
    )
  end
end
