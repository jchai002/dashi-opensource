# Verifies mobile account creation, login, logout, and bearer-session restore.
require "rails_helper"

RSpec.describe "Api::Mobile::V1 accounts", type: :request do
  describe "POST /api/mobile/v1/signup" do
    it "creates an email user and sends a confirmation email" do
      expect {
        post "/api/mobile/v1/signup",
          params: signup_params,
          as: :json
      }.to change(User, :count).by(1)
        .and have_enqueued_mail(UserMailer, :confirmation)

      expect(response).to have_http_status(:created)
      expect(json_body["status"]).to eq("pending_confirmation")
      expect(json_body["confirmation_required"]).to be true
      expect(json_body.dig("user", "email")).to eq("owner@example.com")
      expect(json_body).not_to have_key("token")

      user = User.find_by(email: "owner@example.com")
      expect(user.provider).to eq("email")
      expect(user.uid).to eq("owner@example.com")
      expect(user.confirmation_token).to be_present
      expect(user).not_to be_confirmed
    end

    it "resends confirmation for an existing unconfirmed email user" do
      user = create(:user, :email_provider, :unconfirmed, email: "owner@example.com", uid: "owner@example.com")

      expect {
        post "/api/mobile/v1/signup",
          params: signup_params,
          as: :json
      }.not_to change(User, :count)

      expect(response).to have_http_status(:accepted)
      expect(json_body["status"]).to eq("pending_confirmation")
      expect(json_body["resent"]).to be true
      expect(user.reload.confirmation_token).to be_present
    end

    it "rejects a confirmed duplicate email" do
      create(:user, :email_provider, email: "owner@example.com", uid: "owner@example.com", confirmed_at: Time.current)

      post "/api/mobile/v1/signup",
        params: signup_params,
        as: :json

      expect(response).to have_http_status(:conflict)
      expect(json_body.dig("error", "code")).to eq("email_taken")
    end

    it "rejects invalid signup params with validation details" do
      post "/api/mobile/v1/signup",
        params: signup_params(password: "short", password_confirmation: "different"),
        as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(json_body.dig("error", "code")).to eq("validation_failed")
      expect(json_body.dig("error", "details", "password")).to be_present
    end
  end

  describe "POST /api/mobile/v1/login" do
    it "creates a mobile session and returns token plus profile" do
      user = create(:user, :email_provider, email: "owner@example.com", uid: "owner@example.com", password: "password123", confirmed_at: Time.current)
      business = create(:business, user: user)

      expect {
        post "/api/mobile/v1/login",
          params: login_params(device_name: "Example Owner's iPhone"),
          headers: { "User-Agent" => "DashiMobile/1.0" },
          as: :json
      }.to change(MobileSession, :count).by(1)

      expect(response).to have_http_status(:ok)
      expect(json_body["token_type"]).to eq("Bearer")
      expect(json_body["token"]).to be_present
      expect(json_body.dig("profile", "user", "id")).to eq(user.id)
      expect(json_body.dig("profile", "business", "id")).to eq(business.id)

      session = MobileSession.last
      expect(session.device_name).to eq("Example Owner's iPhone")
      expect(session.user_agent).to eq("DashiMobile/1.0")
      expect(MobileSession.find_by_raw_token(json_body["token"])).to eq(session)
    end

    it "rejects bad passwords" do
      create(:user, :email_provider, email: "owner@example.com", uid: "owner@example.com", password: "password123", confirmed_at: Time.current)

      expect {
        post "/api/mobile/v1/login",
          params: login_params(password: "wrong"),
          as: :json
      }.not_to change(MobileSession, :count)

      expect(response).to have_http_status(:unauthorized)
      expect(json_body.dig("error", "code")).to eq("invalid_credentials")
    end

    it "localizes auth errors from the mobile locale header" do
      create(:user, :email_provider, email: "owner@example.com", uid: "owner@example.com", password: "password123", confirmed_at: Time.current)

      post "/api/mobile/v1/login",
        params: login_params(password: "wrong"),
        headers: { "X-Locale" => "zh" },
        as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(json_body.dig("error", "code")).to eq("invalid_credentials")
      expect(json_body.dig("error", "message")).to eq("邮箱或密码不正确。")
    end

    it "rejects unconfirmed email users and resends confirmation" do
      create(:user, :email_provider, :unconfirmed, email: "owner@example.com", uid: "owner@example.com", password: "password123")

      expect {
        post "/api/mobile/v1/login",
          params: login_params,
          as: :json
      }.to have_enqueued_mail(UserMailer, :confirmation)

      expect(response).to have_http_status(:forbidden)
      expect(json_body.dig("error", "code")).to eq("email_unconfirmed")
    end

    it "tells OAuth-only users to use provider sign-in" do
      create(:user, provider: "google", uid: "google_123", email: "owner@example.com", password_digest: nil)

      post "/api/mobile/v1/login",
        params: login_params,
        as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(json_body.dig("error", "code")).to eq("oauth_provider_required")
    end
  end

  describe "GET /api/mobile/v1/me" do
    it "restores profile state from the bearer token" do
      user = create(:user, :email_provider, confirmed_at: Time.current)
      business = create(:business, user: user)
      _session, raw_token = MobileSession.generate_for!(user: user)

      get "/api/mobile/v1/me",
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body["authenticated"]).to be true
      expect(json_body).not_to have_key("token")
      expect(json_body.dig("profile", "user", "id")).to eq(user.id)
      expect(json_body.dig("profile", "business", "id")).to eq(business.id)
    end
  end

  describe "PATCH /api/mobile/v1/account/change_email" do
    it "stores a pending email change and sends confirmation" do
      user = create(:user, :email_provider, email: "owner@example.com", uid: "owner@example.com", confirmed_at: Time.current)
      _session, raw_token = MobileSession.generate_for!(user: user)

      expect {
        patch "/api/mobile/v1/account/change_email",
          params: { new_email: "NEW@example.com " },
          headers: auth_headers(raw_token),
          as: :json
      }.to have_enqueued_mail(UserMailer, :email_change_confirmation)

      expect(response).to have_http_status(:ok)
      expect(json_body["status"]).to eq("pending_email_confirmation")
      expect(json_body.dig("profile", "user", "unconfirmed_email")).to eq("new@example.com")
      expect(user.reload.unconfirmed_email).to eq("new@example.com")
    end

    it "rejects an email already owned by another user" do
      user = create(:user, :email_provider, email: "owner@example.com", uid: "owner@example.com", confirmed_at: Time.current)
      create(:user, :email_provider, email: "taken@example.com", uid: "taken@example.com", confirmed_at: Time.current)
      _session, raw_token = MobileSession.generate_for!(user: user)

      patch "/api/mobile/v1/account/change_email",
        params: { new_email: "taken@example.com" },
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:conflict)
      expect(json_body.dig("error", "code")).to eq("email_taken")
    end

    it "locks admin email changes" do
      user = create(:user, :email_provider, admin: true, confirmed_at: Time.current)
      _session, raw_token = MobileSession.generate_for!(user: user)

      patch "/api/mobile/v1/account/change_email",
        params: { new_email: "new@example.com" },
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:forbidden)
      expect(json_body.dig("error", "code")).to eq("admin_email_locked")
    end
  end

  describe "PATCH /api/mobile/v1/account/change_password" do
    it "updates an existing password after checking the current password" do
      user = create(:user, :email_provider, password: "password123", confirmed_at: Time.current)
      _session, raw_token = MobileSession.generate_for!(user: user)

      patch "/api/mobile/v1/account/change_password",
        params: {
          current_password: "password123",
          password: "newpassword123",
          password_confirmation: "newpassword123"
        },
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body["status"]).to eq("password_updated")
      expect(user.reload.authenticate("newpassword123")).to be_truthy
    end

    it "lets OAuth users set a first password without a current password" do
      user = create(:user, provider: "google", uid: "google_123", email: "oauth@example.com", password_digest: nil)
      _session, raw_token = MobileSession.generate_for!(user: user)

      patch "/api/mobile/v1/account/change_password",
        params: {
          password: "newpassword123",
          password_confirmation: "newpassword123"
        },
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body.dig("profile", "user", "has_password")).to be true
      expect(user.reload.authenticate("newpassword123")).to be_truthy
    end

    it "rejects an incorrect current password" do
      user = create(:user, :email_provider, password: "password123", confirmed_at: Time.current)
      _session, raw_token = MobileSession.generate_for!(user: user)

      patch "/api/mobile/v1/account/change_password",
        params: {
          current_password: "wrong",
          password: "newpassword123",
          password_confirmation: "newpassword123"
        },
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(json_body.dig("error", "code")).to eq("current_password_incorrect")
    end

    it "returns a JSON validation error when password confirmation does not match" do
      user = create(:user, :email_provider, password: "password123", confirmed_at: Time.current)
      _session, raw_token = MobileSession.generate_for!(user: user)

      patch "/api/mobile/v1/account/change_password",
        params: {
          current_password: "password123",
          password: "newpassword123",
          password_confirmation: "differentpassword"
        },
        headers: auth_headers(raw_token),
        as: :json

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.media_type).to eq("application/json")
      expect(json_body.dig("error", "code")).to eq("password_invalid")
      expect(json_body.dig("error", "message")).to eq(I18n.t("account.edit.password_mismatch"))
    end
  end

  describe "DELETE /api/mobile/v1/account" do
    it "deletes the account and associated mobile sessions after password confirmation" do
      user = create(:user, :email_provider, password: "password123", confirmed_at: Time.current)
      create(:business, user: user)
      _session, raw_token = MobileSession.generate_for!(user: user)

      expect {
        delete "/api/mobile/v1/account",
          params: { password: "password123" },
          headers: auth_headers(raw_token),
          as: :json
      }.to change(User, :count).by(-1)
        .and change(Business, :count).by(-1)
        .and change(MobileSession, :count).by(-1)

      expect(response).to have_http_status(:ok)
      expect(json_body["status"]).to eq("account_deleted")
    end

    it "rejects deletion when the password is wrong" do
      user = create(:user, :email_provider, password: "password123", confirmed_at: Time.current)
      _session, raw_token = MobileSession.generate_for!(user: user)

      expect {
        delete "/api/mobile/v1/account",
          params: { password: "wrong" },
          headers: auth_headers(raw_token),
          as: :json
      }.not_to change(User, :count)

      expect(response).to have_http_status(:unauthorized)
      expect(json_body.dig("error", "code")).to eq("delete_password_incorrect")
    end
  end

  describe "DELETE /api/mobile/v1/logout" do
    it "revokes only the current mobile session" do
      user = create(:user, :email_provider, confirmed_at: Time.current)
      current_session, current_token = MobileSession.generate_for!(user: user, device_name: "iPhone")
      other_session, other_token = MobileSession.generate_for!(user: user, device_name: "iPad")

      delete "/api/mobile/v1/logout",
        headers: auth_headers(current_token),
        as: :json

      expect(response).to have_http_status(:ok)
      expect(json_body["status"]).to eq("logged_out")
      expect(current_session.reload).not_to be_active
      expect(other_session.reload).to be_active
      expect(MobileSession.find_by_raw_token(current_token)).to be_nil
      expect(MobileSession.find_by_raw_token(other_token)).to eq(other_session)
    end
  end

  def signup_params(password: "password123", password_confirmation: "password123")
    {
      name: "Owner",
      email: "OWNER@example.com ",
      password: password,
      password_confirmation: password_confirmation
    }
  end

  def login_params(password: "password123", device_name: nil)
    {
      email: "owner@example.com",
      password: password,
      device_name: device_name
    }.compact
  end

  def auth_headers(raw_token)
    { "Authorization" => "Bearer #{raw_token}" }
  end

  def json_body
    JSON.parse(response.body)
  end
end
