# Converts Google Business Profile review objects into conversations + messages.
# Unlike DM adapters, each review is its own conversation (one-shot, no thread).
# Called by PollGoogleReviewsJob (not ProcessWebhookJob — Google has no webhooks).
# Star ratings are converted from Google's word format ("ONE"→1) and embedded
# in the message content so Brain can reference them in the response.
# Star-only reviews (no comment) are treated the same as text reviews —
# Brain handles them with a simple thank-you or emoji.
module Inbound
  class GoogleReviewAdapter
    # Each review becomes its own conversation + message.
    def process(business, reviews)
      messages = []

      Array(reviews).each do |review|
        review_id = review["reviewId"]
        reviewer_name = review.dig("reviewer", "displayName") || "Google User"
        star_rating = review["starRating"] || "FIVE"
        comment = review.dig("comment") || ""

        conversation = find_or_create_conversation(business, review_id, reviewer_name)
        message = create_message(conversation, star_rating, comment, review_id)
        messages << message if message
      end

      messages
    end

    private

    def find_or_create_conversation(business, review_id, reviewer_name)
      business.conversations.find_or_create_by!(
        platform: "google",
        platform_conversation_id: review_id
      ) do |conv|
        conv.customer_platform_id = review_id
        conv.customer_name = reviewer_name
      end
    end

    def create_message(conversation, star_rating, comment, review_id)
      conversation.messages.find_or_create_by!(platform_message_id: review_id) do |msg|
        msg.direction = :inbound
        msg.content = format_review_content(star_rating, comment)
        msg.status = :unprocessed
      end
    end

    def format_review_content(star_rating, comment)
      num = star_rating_to_number(star_rating)
      stars = "\u2605" * num + "\u2606" * (5 - num)
      comment.present? ? "#{stars}\n\n#{comment}" : stars
    end

    def star_rating_to_number(rating)
      {
        "ONE" => 1, "TWO" => 2, "THREE" => 3,
        "FOUR" => 4, "FIVE" => 5
      }.fetch(rating, 5)
    end
  end
end
