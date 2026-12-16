# Helper for request specs that need an authenticated user session.
# Sets OmniAuth mock auth and hits the callback to establish a session.
module AuthHelper
  def sign_in(user)
    OmniAuth.config.mock_auth[:google] = OmniAuth::AuthHash.new(
      provider: user.provider,
      uid: user.uid,
      info: { email: user.email, name: user.name, image: user.avatar_url }
    )
    get "/auth/google/callback"
  end
  # Initiates the OAuth redirect flow and returns the CSRF state token from
  # the redirect URL. Use this before calling OAuth callback endpoints.
  def oauth_state_for(redirect_path)
    get redirect_path
    state_param = CGI.parse(URI(response.location).query)["state"]&.first
    state_param
  end
end

RSpec.configure do |config|
  config.include AuthHelper, type: :request
end
