require "rails_helper"

RSpec.describe "Confirmations", type: :request do
  describe "GET /confirm" do
    it "confirms the user, signs them in, and creates a business" do
      user = create(:user, :email_provider, :unconfirmed)

      get "/confirm", params: { token: user.confirmation_token }

      expect(user.reload).to be_confirmed
      expect(user.business).to be_present
      expect(response).to redirect_to(onboarding_path)
      expect(flash[:notice]).to include("Email confirmed")
    end

    it "redirects with error for invalid token" do
      get "/confirm", params: { token: "bad_token" }

      expect(response).to redirect_to(login_path)
      expect(flash[:alert]).to include("Invalid or expired")
    end

    it "does not create duplicate business on re-confirmation" do
      user = create(:user, :email_provider)
      create(:business, user: user)

      # Generate a token even though already confirmed, to test idempotency
      user.update!(confirmation_token: "re_confirm_token", confirmed_at: nil)

      expect {
        get "/confirm", params: { token: "re_confirm_token" }
      }.not_to change(Business, :count)
    end
  end
end
