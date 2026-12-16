# OmniAuth configuration for social sign-in (Google + Facebook).
# This is for user identity/login only — not for platform API permissions.
# Platform connections (FB pages, Google Business Profile) use separate
# OAuth flows in Oauth::MetaController and Oauth::GoogleController.
Rails.application.config.middleware.use OmniAuth::Builder do
  provider :google_oauth2,
    ENV["GOOGLE_CLIENT_ID"],
    ENV["GOOGLE_CLIENT_SECRET"],
    scope: "email,profile",
    name: "google"

end

# Only allow POST requests to /auth/:provider (CSRF protection)
OmniAuth.config.allowed_request_methods = [ :post ]
