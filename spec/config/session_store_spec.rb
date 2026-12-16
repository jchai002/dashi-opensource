# Verifies browser sessions are persistent instead of browser-session-only cookies.
require "rails_helper"

RSpec.describe "Session store configuration" do
  it "uses a persistent cookie session that survives browser restarts" do
    options = Rails.application.config.session_options

    expect(options[:key]).to eq("_dashi_session")
    expect(options[:expire_after]).to eq(30.days)
    expect(options[:httponly]).to be true
    expect(options[:same_site]).to eq(:lax)
    expect(options[:secure]).to eq(Rails.env.production?)
  end
end
