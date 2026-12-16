# Rake tasks for testing Google Business Profile API integration.
namespace :google do
  desc "Test Google Reviews API — lists reviews for the first active Google connection"
  task test_reviews: :environment do
    conn = PlatformConnection.active.find_by(platform: "google")

    unless conn
      puts "No active Google connection found."
      exit 1
    end

    puts "Testing Google Reviews API for business: #{conn.business.name}"
    puts "Account: #{conn.credentials['account_id']}"
    puts "Location: #{conn.platform_asset_id}"
    puts ""

    api = GoogleBusinessApi.new(conn)
    data = api.list_reviews

    reviews = data["reviews"] || []
    puts "Found #{reviews.size} review(s):\n\n"

    reviews.each do |review|
      reviewer = review.dig("reviewer", "displayName") || "Anonymous"
      rating = review["starRating"] || "?"
      comment = review["comment"] || "(no comment)"
      time = review["createTime"]
      has_reply = review["reviewReply"].present?

      puts "  #{reviewer} — #{rating} stars (#{time})"
      puts "  #{comment}"
      puts "  Reply: #{has_reply ? 'yes' : 'no'}"
      puts ""
    end
  end
end
