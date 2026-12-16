# Verifies Stripe webhook security and dispatch behavior.
require "rails_helper"

RSpec.describe "Stripe webhooks", type: :request do
  let(:payload) do
    {
      id: "evt_test",
      object: "event",
      type: "customer.subscription.updated",
      data: { object: { id: "sub_test", object: "subscription" } }
    }.to_json
  end

  around do |example|
    original_secret = ENV["STRIPE_WEBHOOK_SECRET"]
    example.run
  ensure
    ENV["STRIPE_WEBHOOK_SECRET"] = original_secret
  end

  it "allows unsigned JSON webhooks outside production for local testing" do
    ENV["STRIPE_WEBHOOK_SECRET"] = "whsec_dummy"
    allow(Billing::StripeWebhookHandler).to receive(:call)

    post "/webhooks/stripe",
      params: payload,
      headers: { "CONTENT_TYPE" => "application/json" }

    expect(response).to have_http_status(:ok)
    expect(Billing::StripeWebhookHandler).to have_received(:call)
  end

  it "rejects dummy webhook secrets in production" do
    ENV["STRIPE_WEBHOOK_SECRET"] = "whsec_dummy"
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))
    allow(Billing::StripeWebhookHandler).to receive(:call)

    post "/webhooks/stripe",
      params: payload,
      headers: { "CONTENT_TYPE" => "application/json" }

    expect(response).to have_http_status(:bad_request)
    expect(Billing::StripeWebhookHandler).not_to have_received(:call)
  end

  it "verifies signed webhooks in production when a real secret is configured" do
    ENV["STRIPE_WEBHOOK_SECRET"] = "whsec_real"
    event = instance_double(Stripe::Event)
    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("production"))
    allow(Stripe::Webhook).to receive(:construct_event)
      .with(payload, "signed-header", "whsec_real")
      .and_return(event)
    allow(Billing::StripeWebhookHandler).to receive(:call).with(event)

    post "/webhooks/stripe",
      params: payload,
      headers: {
        "CONTENT_TYPE" => "application/json",
        "Stripe-Signature" => "signed-header"
      }

    expect(response).to have_http_status(:ok)
    expect(Billing::StripeWebhookHandler).to have_received(:call).with(event)
  end
end
