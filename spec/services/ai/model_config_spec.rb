# Verifies model pricing across Google's announced introductory-rate boundary.
require "rails_helper"

RSpec.describe AI::ModelConfig do
  it "uses the published 2026 introductory rates for Gemini 3.8 Flash" do
    config = described_class.for("gemini-3.8-flash", at: Date.new(2026, 12, 31))

    expect(config).to include(input_cents_per_m: 75, output_cents_per_m: 375)
  end

  it "switches to standard rates on January 1 without mutating the registry" do
    config = described_class.for("gemini-3.8-flash", at: Date.new(2027, 1, 1))

    expect(config).to include(input_cents_per_m: 150, output_cents_per_m: 750)
    expect(described_class.for("gemini-3.8-flash", at: Date.new(2026, 12, 31)))
      .to include(input_cents_per_m: 75, output_cents_per_m: 375)
  end
end
