# Verifies mobile onboarding assistant endpoints reuse the shared assistant service.
require "rails_helper"

RSpec.describe "Api::Mobile::V1 assistant messages", type: :request do
  let(:user) { create(:user, :email_provider, confirmed_at: Time.current) }
  let!(:business) { create(:business, user: user, knowledge_base: nil, onboarded_at: nil) }
  let(:raw_token) { MobileSession.generate_for!(user: user).last }

  describe "GET /api/mobile/v1/assistant_messages" do
    it "starts onboarding when needed and hides the technical seed message" do
      service = instance_double(OnboardingAgentService)
      allow(OnboardingAgentService).to receive(:new).and_return(service)
      allow(service).to receive(:start) do |started_business, channel:|
        expect(started_business).to eq(business)
        expect(channel).to eq("mobile")
        create(:assistant_message, :user_message, business: started_business, content: "Hi, I'd like to set up my business profile.", channel: channel)
        create(:assistant_message, business: started_business, role: "assistant", content: "What type of business do you run?", channel: channel)
      end

      get "/api/mobile/v1/assistant_messages",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(service).to have_received(:start)
      expect(json_body["messages"].length).to eq(1)
      expect(json_body.dig("messages", 0, "role")).to eq("assistant")
      expect(json_body.dig("messages", 0, "content")).to eq("What type of business do you run?")
      expect(json_body.dig("messages", 0, "channel")).to eq("mobile")
      expect(json_body.dig("profile", "onboarding", "next_step")).to eq("content_onboarding")
    end

    it "returns a business-required error before a business exists" do
      user_without_business = create(:user, :email_provider, confirmed_at: Time.current)
      _session, token = MobileSession.generate_for!(user: user_without_business)

      get "/api/mobile/v1/assistant_messages",
        headers: auth_headers(token),
        as: :json

      expect(response).to have_http_status(:conflict)
      expect(json_body.dig("error", "code")).to eq("business_required")
    end
  end

  describe "POST /api/mobile/v1/assistant_messages" do
    it "extracts text and delegates the reply to the onboarding service" do
      service = instance_double(OnboardingAgentService)
      allow(OnboardingAgentService).to receive(:new).and_return(service)
      expect(DocumentContentExtractor).to receive(:extract)
        .with(hash_including(text: "We are a bakery"))
        .and_return("We are a bakery")
      allow(service).to receive(:reply) do |reply_business, content, channel:|
        expect(reply_business).to eq(business)
        expect(content).to eq("We are a bakery")
        expect(channel).to eq("mobile")
        create(:assistant_message, :user_message, business: reply_business, content: content, channel: channel)
        create(:assistant_message, business: reply_business, role: "assistant", content: "What are your hours?", channel: channel)
      end

      post "/api/mobile/v1/assistant_messages",
        params: { content: "We are a bakery" },
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:created)
      expect(service).to have_received(:reply)
      expect(json_body.dig("user_message", "display_text")).to eq("We are a bakery")
      expect(json_body.dig("assistant_message", "content")).to eq("What are your hours?")
      expect(json_body.dig("assistant_message", "channel")).to eq("mobile")
    end

    it "passes uploaded files and URLs through the shared extractor" do
      service = instance_double(OnboardingAgentService)
      file = Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/menu.txt"), "text/plain")

      allow(OnboardingAgentService).to receive(:new).and_return(service)
      expect(DocumentContentExtractor).to receive(:extract) do |text:, files:|
        expect(text).to eq("https://example.com")
        expect(files.first.original_filename).to eq("menu.txt")
        "typed\n\nHere's content from my website:\n\nSite text\n\nHere's my uploaded document:\n\nMenu text"
      end
      allow(service).to receive(:reply) do |reply_business, content, channel:|
        create(:assistant_message, :user_message, business: reply_business, content: content, channel: channel)
        create(:assistant_message, business: reply_business, role: "assistant", content: "What is your address?", channel: channel)
      end

      post "/api/mobile/v1/assistant_messages",
        params: { content: "https://example.com", files: [file] },
        headers: auth_headers(raw_token)

      expect(response).to have_http_status(:created)
      expect(json_body.dig("user_message", "display_text")).to eq("typed")
      expect(json_body.dig("user_message", "attachment_summary", "document_count")).to eq(1)
      expect(json_body.dig("user_message", "attachment_summary", "website_count")).to eq(1)
    end

    it "rejects blank messages" do
      expect(DocumentContentExtractor).to receive(:extract).and_return(nil)

      post "/api/mobile/v1/assistant_messages",
        params: { content: " " },
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:bad_request)
      expect(json_body.dig("error", "code")).to eq("blank_message")
    end
  end

  describe "PATCH /api/mobile/v1/profile/complete_onboarding" do
    it "marks content onboarding complete and returns updated profile state" do
      patch "/api/mobile/v1/profile/complete_onboarding",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(business.reload.onboarded_at).to be_present
      expect(json_body.dig("onboarding", "content_complete")).to be true
      expect(json_body.dig("onboarding", "next_step")).to eq("ready")
    end
  end

  def auth_headers(token)
    { "Authorization" => "Bearer #{token}" }
  end

  def json_body
    JSON.parse(response.body)
  end
end
