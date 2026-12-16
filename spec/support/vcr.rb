# VCR configuration for recording and replaying external API responses.
# Used primarily for AI provider integration tests — records real Gemini/Claude
# responses once, then replays them in CI without needing API keys.
# Legacy Gemini workflow answers use recorded_gemini_responses.rb. New Gemini
# HTTP recordings must use the Interactions endpoint and its native response.
#
# To record new HTTP fixtures, wrap an explicit wire-level example in
# VCR.use_cassette and run only that example with VCR_RECORD=1 and API keys.
# The legacy workflow specs read saved answers directly and do not rerecord.
#
# Normal test runs (CI):
#   bundle exec rspec spec/integration/
require "vcr"

VCR.configure do |c|
  c.cassette_library_dir = "spec/cassettes"
  c.hook_into :webmock
  c.ignore_localhost = true

  c.register_request_matcher :stable_external_uri do |request_1, request_2|
    normalize = lambda do |raw_uri|
      uri = URI(raw_uri)

      if uri.host == "generativelanguage.googleapis.com" && uri.path.end_with?(":generateContent")
        uri.path = uri.path.sub(%r{/models/[^/]+:generateContent\z}, "/models/gemini:generateContent")
        uri.query = nil
      end

      uri.query = nil if uri.host == "generativelanguage.googleapis.com" && uri.path == "/v1beta/interactions"

      uri.to_s
    end

    normalize.call(request_1.uri) == normalize.call(request_2.uri)
  end

  # Filter API keys from recorded cassettes so they're safe to commit.
  c.filter_sensitive_data("<GEMINI_API_KEY>") { ENV.fetch("GEMINI_API_KEY", "filtered") }
  c.filter_sensitive_data("<ANTHROPIC_API_KEY>") { ENV.fetch("ANTHROPIC_API_KEY", "filtered") }

  # Default: playback only. Set VCR_RECORD=1 to record new cassettes.
  c.default_cassette_options = {
    record: ENV["VCR_RECORD"] ? :new_episodes : :none,
    match_requests_on: [ :method, :stable_external_uri ]
  }
end
