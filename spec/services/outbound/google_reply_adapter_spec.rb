# Verifies platform transport acknowledgements, rejection classification, and unchanged application state.
require "rails_helper"

RSpec.describe Outbound::GoogleReplyAdapter do
  let(:business) { create(:business, :with_google) }
  let(:google_conn) { business.google_connection }
  let(:account_id) { google_conn.credentials["account_id"] }
  let(:location_id) { google_conn.platform_asset_id }
  let(:reply_url) { "https://mybusiness.googleapis.com/v4/#{account_id}/#{location_id}/reviews/review_abc/reply" }

  let(:conversation) do
    create(:conversation,
      business: business,
      platform: "google",
      platform_conversation_id: "review_abc"
    )
  end
  let(:message) { create(:message, :approved, conversation: conversation) }

  describe "#deliver_reply" do
    it "posts reply to Google and leaves message status to the delivery job" do
      stub_request(:put, reply_url)
        .with(headers: { "Authorization" => "Bearer test_token" })
        .to_return(status: 200, body: "{}".to_json)

      described_class.new.deliver_reply(message, text: message.owner_response.presence || message.ai_draft)

      expect(message.reload.status).to eq("approved")
    end

    it "uses owner_response when present" do
      message.update!(owner_response: "Thank you for your feedback!")

      stub_request(:put, reply_url)
        .with(body: hash_including("comment" => "Thank you for your feedback!"))
        .to_return(status: 200, body: "{}".to_json)

      described_class.new.deliver_reply(message, text: message.owner_response.presence || message.ai_draft)

      expect(message.reload.status).to eq("approved")
    end

    it "raises on API failure" do
      stub_request(:put, reply_url)
        .to_return(status: 403, body: { error: "forbidden" }.to_json)

      expect { described_class.new.deliver_reply(message, text: message.owner_response.presence || message.ai_draft) }
        .to raise_error(Outbound::DeliveryRejected)
    end
  end
end
