# Verifies web sign-in, sign-out, and browser session behavior.
require "rails_helper"

RSpec.describe "Sessions", type: :request do
  describe "GET /login" do
    it "renders the login page" do
      get "/login"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Sign in with Google")
      expect(response.body).to include("Sign up")
    end

    it "redirects to business dashboard when already logged in" do
      user = create(:user)
      business = create(:business, user: user, sms_number: "+14155550000")
      sign_in(user)

      get "/login"
      expect(response).to redirect_to(business_path(business))
    end
  end

  describe "GET /auth/:provider/callback (create)" do
    it "signs in with Google and redirects to onboarding for new users" do
      OmniAuth.config.mock_auth[:google] = OmniAuth::AuthHash.new(
        provider: "google", uid: "google_123",
        info: { email: "user@example.com", name: "Test User", image: nil }
      )

      get "/auth/google/callback"

      user = User.find_by(provider: "google", uid: "google_123")
      expect(user).to be_present
      expect(response).to redirect_to(onboarding_path)
    end

    it "creates a new business on first login" do
      OmniAuth.config.mock_auth[:google] = OmniAuth::AuthHash.new(
        provider: "google", uid: "fresh_user",
        info: { email: "fresh@example.com", name: "Fresh User", image: nil }
      )

      expect { get "/auth/google/callback" }.to change(Business, :count).by(1)

      user = User.find_by(uid: "fresh_user")
      expect(user.business).to be_present
      expect(user.business.name).to eq("My Business")
      expect(user.business.owner_name).to eq("Fresh User")
    end
  end

  describe "POST /login (email/password)" do
    let!(:user) { create(:user, :email_provider, email: "owner@example.com", uid: "owner@example.com", password: "password123") }
    let!(:business) { create(:business, user: user, sms_number: "+14155550000") }

    it "signs in with valid credentials" do
      post "/login", params: { email: "owner@example.com", password: "password123" }

      expect(response).to redirect_to(business_path(business))
    end

    it "rejects invalid password" do
      post "/login", params: { email: "owner@example.com", password: "wrong" }

      expect(response).to redirect_to(login_path)
      expect(flash[:alert]).to include("Invalid email or password")
    end

    it "rejects unknown email" do
      post "/login", params: { email: "nobody@example.com", password: "password123" }

      expect(response).to redirect_to(login_path)
      expect(flash[:alert]).to include("Invalid email or password")
    end

    it "rejects unconfirmed users" do
      user.update!(confirmed_at: nil)

      post "/login", params: { email: "owner@example.com", password: "password123" }

      expect(response).to redirect_to(login_path)
      expect(flash[:alert]).to include("confirm your email")
    end

    it "tells OAuth users to use their provider button" do
      create(:user, provider: "google", uid: "g_123", email: "oauth@example.com")

      post "/login", params: { email: "oauth@example.com", password: "anything" }

      expect(response).to redirect_to(login_path)
      expect(flash[:alert]).to include("Google sign-in")
    end
  end

  describe "GET /auth/failure" do
    it "redirects to login with error" do
      get "/auth/failure", params: { message: "invalid_credentials" }

      expect(response).to redirect_to(login_path)
      expect(flash[:alert]).to include("invalid_credentials")
    end
  end

  describe "DELETE /logout" do
    it "signs out and redirects to login" do
      user = create(:user)
      create(:business, user: user)
      sign_in(user)

      delete "/logout"

      expect(response).to redirect_to(login_path(logged_out: 1))
      # Verify session is cleared
      get "/businesses"
      expect(response).to redirect_to(login_path)
    end
  end
end
