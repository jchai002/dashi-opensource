require "rails_helper"

RSpec.describe "Onboarding", type: :request do
  let(:user) { create(:user) }
  let!(:business) { create(:business, user: user, knowledge_base: nil, sms_number: nil) }

  describe "GET /onboarding" do
    it "requires authentication" do
      get "/onboarding"
      expect(response).to redirect_to(login_path)
    end

    it "shows the notification setup page" do
      sign_in(user)
      get "/onboarding"

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("How should Dashi reach you?")
    end

    it "redirects to business assistant when notification setup is already complete" do
      business.update!(sms_number: "+14155551234")
      sign_in(user)
      get "/onboarding"

      expect(response).to redirect_to(business_assistant_path)
    end
  end

  describe "PATCH /onboarding/setup_notifications" do
    before { sign_in(user) }

    it "saves SMS channel and redirects to business assistant" do
      patch setup_notifications_onboarding_path, params: {
        notification_channel: "sms", phone_number: "+14155559999"
      }

      expect(response).to redirect_to(business_assistant_path)
      business.reload
      expect(business.notification_channel).to eq("sms")
      expect(business.sms_number).to eq("+14155559999")
    end

    it "saves WhatsApp channel and redirects to business assistant" do
      patch setup_notifications_onboarding_path, params: {
        notification_channel: "whatsapp", phone_number: "+14155559999"
      }

      expect(response).to redirect_to(business_assistant_path)
      business.reload
      expect(business.notification_channel).to eq("whatsapp")
      expect(business.whatsapp_number).to eq("+14155559999")
    end

    it "rejects non-US SMS numbers" do
      patch setup_notifications_onboarding_path, params: {
        notification_channel: "sms", phone_number: "+447700900123"
      }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(business.reload.sms_number).to be_nil
    end

    it "allows international WhatsApp numbers" do
      patch setup_notifications_onboarding_path, params: {
        notification_channel: "whatsapp", phone_number: "+447700900123"
      }

      expect(response).to redirect_to(business_assistant_path)
      expect(business.reload.whatsapp_number).to eq("+447700900123")
    end

    it "rejects blank phone number" do
      patch setup_notifications_onboarding_path, params: {
        notification_channel: "sms", phone_number: ""
      }

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe "after_login_path redirect" do
    it "redirects users without notification setup to onboarding" do
      sign_in(user)

      expect(response).to redirect_to(onboarding_path)
    end

    it "redirects users with notification but no KB to business assistant" do
      business.update!(sms_number: "+14155551234")
      sign_in(user)

      expect(response).to redirect_to(business_assistant_path)
    end

    it "redirects users with linked Telegram but default SMS channel to business assistant" do
      business.update!(telegram_chat_id: 123456, telegram_linked_at: Time.current)
      sign_in(user)

      expect(response).to redirect_to(business_assistant_path)
    end

    it "redirects users with WhatsApp contact but default SMS channel to business assistant" do
      business.update!(whatsapp_number: "+14155551234")
      sign_in(user)

      expect(response).to redirect_to(business_assistant_path)
    end

    it "redirects users with notification and KB to dashboard" do
      business.update!(sms_number: "+14155551234", knowledge_base: "x" * 101)
      sign_in(user)

      expect(response).to redirect_to(business_path(business))
    end
  end
end
