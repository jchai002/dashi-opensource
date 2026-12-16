require "rails_helper"

RSpec.describe Inbound::GoogleReviewAdapter do
  let(:business) { create(:business) }
  let(:adapter) { described_class.new }

  let(:reviews) do
    [{
      "reviewId" => "review_abc123",
      "reviewer" => { "displayName" => "Jane Customer" },
      "starRating" => "FIVE",
      "comment" => "Great mattresses! Very helpful staff.",
      "createTime" => "2026-02-19T10:00:00Z"
    }]
  end

  describe "#process" do
    it "creates a conversation with google platform" do
      expect { adapter.process(business, reviews) }
        .to change(Conversation, :count).by(1)

      conv = Conversation.last
      expect(conv.platform).to eq("google")
      expect(conv.platform_conversation_id).to eq("review_abc123")
      expect(conv.customer_name).to eq("Jane Customer")
    end

    it "creates an inbound message with star rating in content" do
      expect { adapter.process(business, reviews) }
        .to change(Message, :count).by(1)

      msg = Message.last
      expect(msg.direction).to eq("inbound")
      expect(msg.content).to include("★★★★★")
      expect(msg.content).to include("Great mattresses!")
      expect(msg.platform_message_id).to eq("review_abc123")
      expect(msg.status).to eq("unprocessed")
    end

    it "handles different star ratings" do
      reviews.first["starRating"] = "ONE"
      adapter.process(business, reviews)
      expect(Message.last.content).to include("★☆☆☆☆")
    end

    it "deduplicates reviews by review ID" do
      2.times { adapter.process(business, reviews) }
      expect(Message.count).to eq(1)
      expect(Conversation.count).to eq(1)
    end

    it "creates a star-only message for reviews with blank comments" do
      reviews.first["comment"] = ""

      expect { adapter.process(business, reviews) }.to change(Message, :count).by(1)
      expect(Message.last.content).to eq("★★★★★")
    end

    it "processes multiple reviews" do
      second_review = {
        "reviewId" => "review_def456",
        "reviewer" => { "displayName" => "Bob Reviewer" },
        "starRating" => "THREE",
        "comment" => "Decent prices.",
        "createTime" => "2026-02-19T11:00:00Z"
      }

      messages = adapter.process(business, reviews + [second_review])
      expect(messages.size).to eq(2)
      expect(Conversation.count).to eq(2)
    end

    it "defaults reviewer name when missing" do
      reviews.first["reviewer"] = {}
      adapter.process(business, reviews)
      expect(Conversation.last.customer_name).to eq("Google User")
    end
  end
end
