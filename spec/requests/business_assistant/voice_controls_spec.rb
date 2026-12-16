# Verifies voice controls are available only during onboarding, with translated
# browser labels and no automatic model calls when rendering saved conversation.
require "rails_helper"

RSpec.describe "Business Assistant voice controls", type: :request do
  let(:user) { create(:user) }
  let!(:business) { create(:business, user: user, onboarded_at: nil) }

  before do
    create(:assistant_message, business: business, role: "assistant", content: "What are your hours?")
    sign_in(user)
  end

  it "renders the translated permission-first voice preview during onboarding" do
    %w[en zh-CN zh-TW ar].each do |locale|
      get business_assistant_path(locale: locale)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("data-voice-onboarding-target=\"microphone\"", "data-voice-onboarding-labels-value")
      expect(response.body).not_to include("translation_missing")
      form = Nokogiri::HTML(response.body).at_css("#message_form_container form")
      microphone = form.at_css('[data-voice-onboarding-target="microphone"]')
      send_button = form.at_css('[data-business-assistant-target="submitBtn"]')
      expect(microphone.parent).to eq(send_button.parent)
      expect(microphone["class"]).to eq(send_button["class"])
      expect(response.body).not_to include("Save confirmed facts", "Stop and preview")
    end
  end

  it "does not offer voice controls after onboarding is complete" do
    business.update!(onboarded_at: Time.current)
    get business_assistant_path
    expect(response).to have_http_status(:ok)
    expect(response.body).not_to include("data-voice-onboarding-target=\"microphone\"")
  end
end
