require "rails_helper"

RSpec.describe "Webhooks::Telegram", type: :request do
  let(:business) { create(:business, telegram_chat_id: 123456, notification_channel: "telegram") }

  before do
    ENV["TELEGRAM_BOT_TOKEN"] = "test_bot_token"
    # Stub all outgoing Telegram API calls
    stub_request(:post, /api\.telegram\.org/).to_return(
      status: 200, body: { ok: true, result: {} }.to_json
    )
    # Default: classifier returns :revise for non-explicit replies
    allow_any_instance_of(OwnerIntentClassifier).to receive(:classify).and_return(:revise)
  end

  after do
    ENV.delete("TELEGRAM_BOT_TOKEN")
    ENV.delete("TELEGRAM_WEBHOOK_SECRET")
  end

  describe "POST /webhooks/telegram" do
    context "/start command (linking)" do
      it "links a business when token matches" do
        business.update!(telegram_link_token: "abc123", telegram_chat_id: nil)

        payload = {
          message: {
            text: "/start abc123",
            chat: { id: 999888 },
            from: { id: 999888 }
          }
        }

        post "/webhooks/telegram", params: payload.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response).to have_http_status(:ok)
        business.reload
        expect(business.telegram_chat_id).to eq(999888)
        expect(business.telegram_link_token).to be_nil
        expect(business.telegram_linked_at).to be_present
        expect(business.notification_address).to eq("telegram:999888")
      end

      it "ignores invalid tokens" do
        payload = {
          message: {
            text: "/start invalid_token",
            chat: { id: 999 },
            from: { id: 999 }
          }
        }

        post "/webhooks/telegram", params: payload.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response).to have_http_status(:ok)
      end
    end

    context "callback queries (button presses)" do
      let(:conversation) { create(:conversation, business: business) }
      let!(:message) do
        create(:message, :with_draft, conversation: conversation,
               status: :pending_approval, notified_at: 1.minute.ago)
      end

      it "approves a message" do
        payload = {
          callback_query: {
            id: "cb_123",
            data: "approve:#{message.id}",
            from: { id: 123456 }
          }
        }

        post "/webhooks/telegram", params: payload.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response).to have_http_status(:ok)
        expect(message.reload.status).to eq("approved")
        expect(message.owner_response).to eq(message.ai_draft)
      end

      it "rejects a message" do
        payload = {
          callback_query: {
            id: "cb_456",
            data: "reject:#{message.id}",
            from: { id: 123456 }
          }
        }

        post "/webhooks/telegram", params: payload.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response).to have_http_status(:ok)
        expect(message.reload.status).to eq("rejected")
      end

      it "accepts a KB suggestion via button" do
        conversation = create(:conversation, business: business)
        msg = create(:message, :with_draft, conversation: conversation)
        suggestion = create(:kb_suggestion, business: business, message: msg, status: :pending)

        payload = {
          callback_query: {
            id: "cb_kb_1",
            data: "kb_accept:#{suggestion.id}",
            from: { id: 123456 }
          }
        }

        expect {
          post "/webhooks/telegram", params: payload.to_json,
            headers: { "Content-Type" => "application/json" }
        }.to have_enqueued_job(ApplyKbSuggestionJob).with(suggestion.id)

        expect(response).to have_http_status(:ok)
        expect(suggestion.reload.status).to eq("accepted")
      end

      it "rejects a KB suggestion via button" do
        conversation = create(:conversation, business: business)
        msg = create(:message, :with_draft, conversation: conversation)
        suggestion = create(:kb_suggestion, business: business, message: msg, status: :pending)

        payload = {
          callback_query: {
            id: "cb_kb_2",
            data: "kb_reject:#{suggestion.id}",
            from: { id: 123456 }
          }
        }

        post "/webhooks/telegram", params: payload.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response).to have_http_status(:ok)
        expect(suggestion.reload.status).to eq("rejected")
      end

      it "ignores callback for non-pending message" do
        message.update!(status: :sent)

        payload = {
          callback_query: {
            id: "cb_789",
            data: "approve:#{message.id}",
            from: { id: 123456 }
          }
        }

        post "/webhooks/telegram", params: payload.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response).to have_http_status(:ok)
        expect(message.reload.status).to eq("sent")
      end
    end

    context "text replies (revision feedback)" do
      let(:conversation) { create(:conversation, business: business) }
      let!(:message) do
        create(:message, :with_draft, conversation: conversation,
               status: :pending_approval, notified_at: 1.minute.ago)
      end

      it "triggers revision for text reply" do
        payload = {
          message: {
            text: "Make it more friendly",
            chat: { id: 123456 },
            from: { id: 123456 }
          }
        }

        expect {
          post "/webhooks/telegram", params: payload.to_json,
            headers: { "Content-Type" => "application/json" }
        }.to have_enqueued_job(ReviseDraftJob).with(message.id)

        expect(response).to have_http_status(:ok)
        expect(message.reload.status).to eq("revising")
        expect(message.owner_response).to eq("Make it more friendly")
      end
    end

    context "intent classification for text replies" do
      let(:conversation) { create(:conversation, business: business) }
      let!(:message) do
        create(:message, :with_draft, conversation: conversation,
               status: :pending_approval, notified_at: 1.minute.ago)
      end

      it "approves when classifier detects approve intent" do
        allow_any_instance_of(OwnerIntentClassifier).to receive(:classify).and_return(:approve)

        payload = {
          message: { text: "yes send it", chat: { id: 123456 }, from: { id: 123456 } }
        }

        post "/webhooks/telegram", params: payload.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response).to have_http_status(:ok)
        expect(message.reload.status).to eq("approved")
      end

      it "rejects when classifier detects reject intent" do
        allow_any_instance_of(OwnerIntentClassifier).to receive(:classify).and_return(:reject)

        payload = {
          message: { text: "no don't send", chat: { id: 123456 }, from: { id: 123456 } }
        }

        post "/webhooks/telegram", params: payload.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response).to have_http_status(:ok)
        expect(message.reload.status).to eq("rejected")
      end

      it "revises when classifier detects revise intent" do
        allow_any_instance_of(OwnerIntentClassifier).to receive(:classify).and_return(:revise)

        payload = {
          message: { text: "add our phone number", chat: { id: 123456 }, from: { id: 123456 } }
        }

        expect {
          post "/webhooks/telegram", params: payload.to_json,
            headers: { "Content-Type" => "application/json" }
        }.to have_enqueued_job(ReviseDraftJob).with(message.id)

        expect(response).to have_http_status(:ok)
        expect(message.reload.status).to eq("revising")
      end
    end

    context "webhook secret verification" do
      it "rejects requests with wrong secret" do
        ENV["TELEGRAM_WEBHOOK_SECRET"] = "correct_secret"

        payload = { message: { text: "hi", chat: { id: 1 }, from: { id: 1 } } }

        post "/webhooks/telegram", params: payload.to_json,
          headers: {
            "Content-Type" => "application/json",
            "X-Telegram-Bot-Api-Secret-Token" => "wrong_secret"
          }

        expect(response).to have_http_status(:unauthorized)
      end

      it "accepts requests with correct secret" do
        ENV["TELEGRAM_WEBHOOK_SECRET"] = "correct_secret"

        payload = { message: { text: "hi", chat: { id: 1 }, from: { id: 1 } } }

        post "/webhooks/telegram", params: payload.to_json,
          headers: {
            "Content-Type" => "application/json",
            "X-Telegram-Bot-Api-Secret-Token" => "correct_secret"
          }

        expect(response).to have_http_status(:ok)
      end

      it "allows requests when no secret is configured" do
        ENV.delete("TELEGRAM_WEBHOOK_SECRET")

        payload = { message: { text: "hi", chat: { id: 1 }, from: { id: 1 } } }

        post "/webhooks/telegram", params: payload.to_json,
          headers: { "Content-Type" => "application/json" }

        expect(response).to have_http_status(:ok)
      end
    end
  end
end
