require "rails_helper"

RSpec.describe GoogleBusinessApi do
  let(:business) { create(:business, :with_google) }
  let(:google_conn) { business.google_connection }
  let(:api) { described_class.new(google_conn) }
  let(:account_id) { google_conn.credentials["account_id"] }
  let(:location_id) { google_conn.platform_asset_id }
  let(:reviews_url) { "https://mybusiness.googleapis.com/v4/#{account_id}/#{location_id}/reviews" }

  before do
    ENV["GOOGLE_CLIENT_ID"] = "test_client_id"
    ENV["GOOGLE_CLIENT_SECRET"] = "test_client_secret"
  end

  after do
    ENV.delete("GOOGLE_CLIENT_ID")
    ENV.delete("GOOGLE_CLIENT_SECRET")
  end

  describe "#list_reviews" do
    it "fetches reviews from Google API" do
      stub_request(:get, reviews_url)
        .with(headers: { "Authorization" => "Bearer test_token" })
        .to_return(status: 200, body: { reviews: [{ reviewId: "r1" }] }.to_json)

      result = api.list_reviews
      expect(result["reviews"].size).to eq(1)
    end

    it "refreshes token on 401 and retries" do
      stub_request(:get, reviews_url)
        .with(headers: { "Authorization" => "Bearer test_token" })
        .to_return(status: 401, body: "unauthorized")

      stub_request(:post, "https://oauth2.googleapis.com/token")
        .to_return(status: 200, body: { access_token: "new_token" }.to_json)

      stub_request(:get, reviews_url)
        .with(headers: { "Authorization" => "Bearer new_token" })
        .to_return(status: 200, body: { reviews: [] }.to_json)

      result = api.list_reviews
      expect(result["reviews"]).to eq([])
      expect(google_conn.reload.access_token).to eq("new_token")
    end

    it "raises on non-401 errors" do
      stub_request(:get, reviews_url)
        .to_return(status: 500, body: "server error")

      expect { api.list_reviews }.to raise_error(/Google API error/)
    end

    it "paginates through all pages of reviews" do
      stub_request(:get, reviews_url)
        .to_return(status: 200, body: {
          reviews: [{ reviewId: "r1" }, { reviewId: "r2" }],
          nextPageToken: "page2_token"
        }.to_json)

      stub_request(:get, "#{reviews_url}?pageToken=page2_token")
        .to_return(status: 200, body: {
          reviews: [{ reviewId: "r3" }]
        }.to_json)

      result = api.list_reviews
      expect(result["reviews"].map { |r| r["reviewId"] }).to eq(%w[r1 r2 r3])
    end

    it "returns all reviews when there is no nextPageToken" do
      stub_request(:get, reviews_url)
        .to_return(status: 200, body: {
          reviews: [{ reviewId: "r1" }]
        }.to_json)

      result = api.list_reviews
      expect(result["reviews"].size).to eq(1)
    end
  end

  describe "#reply_to_review" do
    it "posts a reply" do
      review_name = "#{account_id}/#{location_id}/reviews/r1"

      stub_request(:put, "https://mybusiness.googleapis.com/v4/#{review_name}/reply")
        .with(
          body: { comment: "Thank you!" }.to_json,
          headers: { "Authorization" => "Bearer test_token" }
        )
        .to_return(status: 200, body: "{}".to_json)

      api.reply_to_review(review_name, "Thank you!")
    end
  end
end
