# Configures the Stripe SDK. Dummy keys in local env files are intentionally
# accepted at boot so development can run before a real Stripe account exists.
Stripe.api_key = ENV["STRIPE_SECRET_KEY"] if defined?(Stripe) && ENV["STRIPE_SECRET_KEY"].present?
