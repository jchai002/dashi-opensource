require "rails_helper"

RSpec.describe "Admin::Businesses", type: :request do
  let!(:user) { create(:user) }
  let!(:business) { create(:business, :with_facebook, user: user) }

  before { sign_in(user) }

  describe "GET /businesses/:id" do
    it "renders the dashboard successfully" do
      get business_path(business)
      expect(response).to have_http_status(:ok)
    end

    it "links to the internal usage and billing page without using the Stripe portal label" do
      get business_path(business)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Usage and billing")
      expect(response.body).not_to include("Manage billing")
    end

    it "shows the comments tab and comment drafts" do
      conversation = create(:conversation,
        business: business,
        platform: "instagram",
        conversation_type: :comment,
        customer_name: "Commenter")
      create(:message, :with_draft,
        conversation: conversation,
        content: "Love this post!",
        ai_draft: "Thank you!")

      get business_path(business)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Comments (1)")
      expect(response.body).to include("Love this post!")
      expect(response.body).to include("Thank you!")
    end
  end

  describe "PATCH /businesses/:id" do
    it "updates settings when the legacy notification address is blank" do
      business.update_columns(
        notification_address: nil,
        notification_channel: "telegram",
        sms_number: nil,
        whatsapp_number: "+14155551234",
        telegram_chat_id: nil
      )

      patch business_path(business),
        params: { business: { notification_channel: "whatsapp" } },
        headers: { "Accept" => "text/vnd.turbo-stream.html" }

      expect(response).to have_http_status(:ok)
      expect(business.reload.notification_channel).to eq("whatsapp")
      expect(response.body).not_to include(I18n.t("businesses.edit.channel_needs_telegram"))
      expect(response.body).not_to include("Notification address")
    end
  end

  describe "PATCH /businesses/:id/set_default_posting_target" do
    it "sets the selected connection as cross-post default" do
      conn_a = business.facebook_connection
      conn_b = create(:platform_connection, :facebook, business: business, default_posting_target: false)

      patch set_default_posting_target_business_path(business), params: { connection_id: conn_b.id }

      expect(response).to redirect_to(business_path(business))
      expect(conn_b.reload.default_posting_target).to be true
      expect(conn_a.reload.default_posting_target).to be false
    end

    it "responds with turbo stream that updates the card" do
      conn_a = business.facebook_connection
      conn_b = create(:platform_connection, :facebook, business: business, default_posting_target: false)

      patch set_default_posting_target_business_path(business),
        params: { connection_id: conn_b.id },
        headers: { "Accept" => "text/vnd.turbo-stream.html" }

      expect(response.media_type).to eq("text/vnd.turbo-stream.html")
      expect(response.body).to include('action="update"')
      expect(response.body).to include('target="edit_platform_connections"')
      expect(response.body).to include('target="async_flash"')
    end

    it "does not affect Instagram connections when switching Facebook default" do
      conn_a = business.facebook_connection
      conn_b = create(:platform_connection, :facebook, business: business, default_posting_target: false)
      ig = create(:platform_connection, :instagram, business: business, default_posting_target: true)

      patch set_default_posting_target_business_path(business), params: { connection_id: conn_b.id }

      expect(conn_b.reload.default_posting_target).to be true
      expect(ig.reload.default_posting_target).to be true
    end
  end
end
