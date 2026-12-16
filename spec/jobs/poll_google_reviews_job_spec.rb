require "rails_helper"

RSpec.describe PollGoogleReviewsJob, type: :job do
  let!(:business) { create(:business, :with_google) }
  let!(:google_conn) { business.google_connection.tap { |c| c.update!(last_polled_at: 1.hour.ago) } }

  let(:reviews_response) do
    {
      "reviews" => [{
        "reviewId" => "review_new",
        "reviewer" => { "displayName" => "New Reviewer" },
        "starRating" => "FOUR",
        "comment" => "Good service!",
        "createTime" => 5.minutes.ago.iso8601
      }]
    }
  end

  describe "#perform" do
    it "fetches new reviews and enqueues DraftResponseJob" do
      api = instance_double(GoogleBusinessApi)
      allow(GoogleBusinessApi).to receive(:new).with(google_conn).and_return(api)
      allow(api).to receive(:list_reviews).and_return(reviews_response)

      expect {
        PollGoogleReviewsJob.perform_now
      }.to have_enqueued_job(DraftResponseJob)

      expect(Message.last.content).to include("Good service!")
    end

    it "skips reviews that already have replies" do
      reviews_response["reviews"].first["reviewReply"] = { "comment" => "Thanks!" }

      api = instance_double(GoogleBusinessApi)
      allow(GoogleBusinessApi).to receive(:new).with(google_conn).and_return(api)
      allow(api).to receive(:list_reviews).and_return(reviews_response)

      expect {
        PollGoogleReviewsJob.perform_now
      }.not_to have_enqueued_job(DraftResponseJob)

      message = Message.last
      expect(message.status).to eq("sent")
      expect(message.owner_response).to eq("Thanks!")
      expect(message.ai_draft).to be_nil
    end

    it "marks an existing pending review as directly answered when Google reply changes later" do
      conversation = create(:conversation,
                            business: business,
                            platform: "google",
                            platform_conversation_id: "review_old",
                            customer_platform_id: "review_old")
      message = create(:message, :with_draft,
                       conversation: conversation,
                       platform_message_id: "review_old",
                       content: "★★☆☆☆\n\nSlow service.")

      reviews_response["reviews"] = [{
        "reviewId" => "review_old",
        "reviewer" => { "displayName" => "Old Reviewer" },
        "starRating" => "TWO",
        "comment" => "Slow service.",
        "createTime" => 2.hours.ago.iso8601,
        "updateTime" => 5.minutes.ago.iso8601,
        "reviewReply" => { "comment" => "Sorry about the wait. Please contact us directly." }
      }]

      api = instance_double(GoogleBusinessApi)
      allow(GoogleBusinessApi).to receive(:new).with(google_conn).and_return(api)
      allow(api).to receive(:list_reviews).and_return(reviews_response)

      expect {
        PollGoogleReviewsJob.perform_now
      }.not_to have_enqueued_job(DraftResponseJob)

      message.reload
      expect(message.status).to eq("sent")
      expect(message.owner_response).to eq("Sorry about the wait. Please contact us directly.")
      expect(message.ai_draft).to be_nil
    end

    it "cancels an approved auto-reply candidate when Google already has an owner reply" do
      conversation = create(:conversation,
                            business: business,
                            platform: "google",
                            platform_conversation_id: "review_auto",
                            customer_platform_id: "review_auto")
      message = create(:message, :approved,
                       conversation: conversation,
                       platform_message_id: "review_auto",
                       content: "★★★★★\n\nGreat!")

      reviews_response["reviews"] = [{
        "reviewId" => "review_auto",
        "reviewer" => { "displayName" => "Happy Reviewer" },
        "starRating" => "FIVE",
        "comment" => "Great!",
        "createTime" => 2.hours.ago.iso8601,
        "updateTime" => 5.minutes.ago.iso8601,
        "reviewReply" => { "comment" => "Thanks for visiting!" }
      }]

      api = instance_double(GoogleBusinessApi)
      allow(GoogleBusinessApi).to receive(:new).with(google_conn).and_return(api)
      allow(api).to receive(:list_reviews).and_return(reviews_response)

      expect {
        PollGoogleReviewsJob.perform_now
      }.not_to have_enqueued_job(PostResponseJob)

      message.reload
      expect(message.status).to eq("sent")
      expect(message.owner_response).to eq("Thanks for visiting!")
      expect(message.ai_draft).to be_nil
    end

    it "skips when no Google connections exist" do
      google_conn.destroy!

      expect(GoogleBusinessApi).not_to receive(:new)
      PollGoogleReviewsJob.perform_now
    end

    it "updates last_polled_at on the connection" do
      api = instance_double(GoogleBusinessApi)
      allow(GoogleBusinessApi).to receive(:new).and_return(api)
      allow(api).to receive(:list_reviews).and_return({ "reviews" => [] })

      expect {
        PollGoogleReviewsJob.perform_now
      }.to change { google_conn.reload.last_polled_at }
    end

    it "continues polling other connections if one fails" do
      business2 = create(:business, :with_google, name: "Second Business")
      google_conn2 = business2.google_connection

      api1 = instance_double(GoogleBusinessApi)
      api2 = instance_double(GoogleBusinessApi)

      allow(GoogleBusinessApi).to receive(:new).with(google_conn).and_return(api1)
      allow(GoogleBusinessApi).to receive(:new).with(google_conn2).and_return(api2)

      allow(api1).to receive(:list_reviews).and_raise("API down")
      allow(api2).to receive(:list_reviews).and_return({ "reviews" => [] })

      # Should not raise — error is logged and other connections still polled
      expect { PollGoogleReviewsJob.perform_now }.not_to raise_error
    end
  end
end
