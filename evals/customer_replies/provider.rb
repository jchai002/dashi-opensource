# Promptfoo's Ruby entry point: forwards source inputs to Brain via the local DB harness.
# Judge context is intentionally ignored; generation never reads gold or rubrics.
require "json"

def call_api(prompt, _options, _context)
  raise "Set RAILS_ENV=test" unless ENV["RAILS_ENV"] == "test"
  raise "GEMINI_API_KEY is required for live generation" if ENV["GEMINI_API_KEY"].to_s.empty?

  require_relative "../../config/environment"
  require_relative "harness"
  ActiveJob::Base.queue_adapter = :test

  input = JSON.parse(prompt)
  result = CustomerReplyHarness.new.run(
    business: input.fetch("business"), question: input.fetch("question"),
    current_time: input.fetch("current_time"), platform: input.fetch("platform"),
    provider: AI::ProviderFactory.dm_provider, booking: input["booking"]
  )
  raise "Brain did not save a customer reply (#{result.fetch(:status)})" if result[:answer].to_s.empty?

  {
    # Booking judgments need both the customer-visible answer and observed tool evidence.
    "output" => input["booking"] ? JSON.generate(result.slice(:answer, :tool_calls, :booking_params)) : result.fetch(:answer),
    "metadata" => { "model" => result.fetch(:model), "status" => result.fetch(:status), "generation_input" => input }
  }
rescue StandardError => e
  { "error" => "#{e.class}: #{e.message}" }
end
