# Verifies generated post API publishing handles Instagram media readiness.
require "rails_helper"

RSpec.describe PublishPostJob, type: :job do
  before do
    ActiveJob::Base.queue_adapter = :test
    allow(Turbo::StreamsChannel).to receive(:broadcast_refresh_to)
    allow(Turbo::StreamsChannel).to receive(:broadcast_replace_to)
    allow(Turbo::StreamsChannel).to receive(:broadcast_prepend_to)
    allow(Turbo::StreamsChannel).to receive(:broadcast_remove_to)
  end

  it "waits for Instagram image containers before publishing a carousel" do
    business = create(:business, :with_instagram)
    post = create(
      :generated_post,
      :ready,
      :instagram,
      :photo_post,
      business: business,
      title: "Lunch",
      post_body: "Fresh noodles",
      publishing: true
    )
    2.times do |index|
      post.output_images.attach(
        io: StringIO.new("image #{index}"),
        filename: "post_#{index}.jpg",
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

    described_class.perform_now(post.id)

    expect(calls).to eq([
      [ :status, "child_1" ],
      [ :status, "child_2" ],
      [ :status, "carousel_1" ],
      [ :publish, "carousel_1" ]
    ])
    post.reload
    expect(post).to be_posted
    expect(post.publish_error).to be_nil
    expect(post.post_url).to eq("https://www.instagram.com/p/abc123/")
  end
end
