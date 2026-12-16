require "rails_helper"

RSpec.describe "Admin::Dashboard", type: :request do
  let(:admin) { create(:user, admin: true) }
  let!(:business) { create(:business, user: admin) }

  before { sign_in(admin) }

  describe "GET /admin" do
    it "renders the admin dashboard" do
      get "/admin"
      expect(response).to have_http_status(:ok)
    end

    it "shows per-business AI usage stats" do
      3.times { create(:ai_usage_log, business: business) }

      get "/admin"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(business.name)
    end

    it "redirects non-admin users" do
      non_admin = create(:user)
      sign_in(non_admin)

      get "/admin"
      expect(response).to redirect_to(root_path)
    end
  end
end
