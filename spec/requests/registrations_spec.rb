require "rails_helper"

RSpec.describe "Registrations", type: :request do
  describe "GET /signup" do
    it "renders the signup page" do
      get "/signup"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Sign up")
    end
  end

  describe "POST /signup" do
    it "creates a user and sends confirmation email" do
      expect {
        post "/signup", params: {
          name: "Jane",
          email: "jane@example.com",
          password: "password123",
          password_confirmation: "password123"
        }
      }.to change(User, :count).by(1)
        .and have_enqueued_mail(UserMailer, :confirmation)

      expect(response).to redirect_to(login_path)
      expect(flash[:notice]).to include("Check your email")

      user = User.last
      expect(user.provider).to eq("email")
      expect(user.uid).to eq("jane@example.com")
      expect(user.confirmation_token).to be_present
      expect(user).not_to be_confirmed
    end

    it "re-renders with errors when email is taken" do
      create(:user, :email_provider, email: "taken@example.com", uid: "taken@example.com")

      post "/signup", params: {
        email: "taken@example.com",
        password: "password123",
        password_confirmation: "password123"
      }

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "re-renders with errors when password is too short" do
      post "/signup", params: {
        email: "new@example.com",
        password: "short",
        password_confirmation: "short"
      }

      expect(response).to have_http_status(:unprocessable_entity)
    end

    it "re-renders with errors when passwords don't match" do
      post "/signup", params: {
        email: "new@example.com",
        password: "password123",
        password_confirmation: "different"
      }

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end
end
