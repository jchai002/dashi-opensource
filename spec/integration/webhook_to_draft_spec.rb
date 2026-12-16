require "rails_helper"

# End-to-end integration test: Facebook webhook POST → ProcessWebhookJob →
# DraftResponseJob → message has AI draft → SendNotificationJob enqueued.
# Replays a historical AI answer at the provider interface; uses WebMock for Facebook Graph API calls.
RSpec.describe "Webhook to draft pipeline", type: :request do
  let(:business) { create(:business, :with_facebook) }
  let(:page_id) { business.platform_connections.find_by(platform: "facebook").platform_asset_id }

  let(:webhook_payload) do
    {
      object: "page",
      entry: [ {
        id: page_id,
        time: Time.current.to_i,
        messaging: [ {
          sender: { id: "customer_123" },
          recipient: { id: page_id },
          timestamp: Time.current.to_i * 1000,
          message: {
            mid: "mid_integration_test_#{SecureRandom.hex(4)}",
            text: "Hi, what time do you close today?"
          }
        } ]
      } ]
    }
  end

  before do
    ENV["META_APP_SECRET"] = "test_secret"

    # Stub Facebook Graph API call for customer name lookup
    stub_request(:get, /graph\.facebook\.com.*customer_123/)
      .to_return(status: 200, body: { first_name: "Test", last_name: "Customer" }.to_json)
  end

  after do
    ENV.delete("META_APP_SECRET")
  end

  it "processes a webhook and produces an AI draft" do
    # Step 1: POST webhook (simulating Meta's callback)
    body = webhook_payload.to_json
    signature = "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", "test_secret", body)

    post "/webhooks/meta", params: body,
      headers: { "Content-Type" => "application/json", "X-Hub-Signature-256" => signature }

    expect(response).to have_http_status(:ok)

    # Step 2: Run ProcessWebhookJob inline (controller enqueues with perform_later)
    expect(ProcessWebhookJob).to have_been_enqueued
    ProcessWebhookJob.perform_now(business.id, "facebook", webhook_payload.deep_stringify_keys)

    # Verify conversation and message were created
    conversation = business.conversations.find_by(platform: "facebook")
    expect(conversation).to be_present
    expect(conversation.customer_name).to eq("Test Customer")

    message = conversation.messages.last
    expect(message.content).to eq("Hi, what time do you close today?")
    expect(message.status).to eq("unprocessed")

    # Step 3: Run DraftResponseJob inline with the saved AI response
    replay_gemini_response("webhook_e2e_draft") do
      DraftResponseJob.perform_now(message.id)
    end

    message.reload
    expect(message.status).to eq("pending_approval")
    expect(message.ai_draft).to be_present
    expect(message.ai_draft.downcase).to match(/7|pm|close/)
    expect(message.ai_provider).to be_present

    # Step 4: Verify SendNotificationJob was enqueued
    expect(SendNotificationJob).to have_been_enqueued.with(message.id)
  end
end
