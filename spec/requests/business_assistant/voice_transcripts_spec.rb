# Verifies explicit authenticated voice saves and safe failures at the web boundary.
require "rails_helper"

RSpec.describe "Business Assistant voice transcript saves", type: :request do
  let(:user) { create(:user) }
  let!(:business) { create(:business, user: user, onboarded_at: nil) }
  let(:extractor) { instance_double(OnboardingAgentService) }

  before do
    allow(OnboardingAgentService).to receive(:new).and_return(extractor)
    allow(extractor).to receive(:extract_knowledge)
  end

  it "requires authentication" do
    post business_assistant_voice_transcripts_path, params: { content: "Hours" }, as: :json
    expect(response).to redirect_to(login_path)
    expect(extractor).not_to have_received(:extract_knowledge)
  end

  it "saves only the confirmed content for the current business and enables completion" do
    other = create(:business)
    sign_in(user)
    post business_assistant_voice_transcripts_path, params: { content: "Confirmed hours", assistant: "Invented prices", business_id: other.id }, as: :json
    expect(response).to have_http_status(:created)
    expect(business.assistant_messages.sole).to have_attributes(content: "Confirmed hours", channel: "voice")
    expect(other.assistant_messages).to be_empty
    expect(extractor).not_to have_received(:extract_knowledge)
    expect(ExtractKnowledgeJob).to have_been_enqueued.with(business.id, voice_message_id: business.assistant_messages.sole.id)
    get business_assistant_path
    expect(Nokogiri::HTML(response.body).at_css("#header_actions").text).to include(I18n.t("business_assistant.show.done"))
  end

  it "rejects empty text and completed businesses" do
    sign_in(user)
    post business_assistant_voice_transcripts_path, params: { content: " " }, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    business.update!(onboarded_at: Time.current)
    post business_assistant_voice_transcripts_path, params: { content: "Hours" }, as: :json
    expect(response).to have_http_status(:forbidden)
    expect(extractor).not_to have_received(:extract_knowledge)
  end

  it "renders both voice roles in the shared chat without another generated reply" do
    sign_in(user)
    expect(extractor).not_to receive(:reply)
    post business_assistant_voice_transcripts_path, params: { content: "Nine to five", assistant_content: "And Sundays?", turn_id: SecureRandom.uuid }, as: :json
    expect(response).to have_http_status(:created)
    expect(business.assistant_messages.chronological.pluck(:role)).to eq(%w[user assistant])
    expect(response.parsed_body.fetch("stream")).to include("Nine to five", "And Sundays?", 'target="messages"')
    get business_assistant_path
    expect(response.body).to include("Nine to five", "And Sundays?")
    expect(response.body).not_to include("Save confirmed facts", "Stop and preview")
  end

  it "does not run model extraction in the transcript HTTP request" do
    sign_in(user)
    expect(extractor).not_to receive(:extract_knowledge)
    post business_assistant_voice_transcripts_path, params: { content: "Hours" }, as: :json
    expect(response).to have_http_status(:created)
    expect(business.assistant_messages.count).to eq(1)
    expect(ExtractKnowledgeJob).to have_been_enqueued
  end
end
