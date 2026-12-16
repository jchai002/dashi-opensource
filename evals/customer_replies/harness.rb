# Runs a synthetic customer DM through the real Brain, then rolls back all DB writes.
# Run directly for an offline smoke check; Promptfoo can reuse the class later.
if $PROGRAM_NAME == __FILE__
  abort "Set RAILS_ENV=test and DATABASE_URL to local dashi_public_ai_eval" unless ENV["RAILS_ENV"] == "test"
  require_relative "../../config/environment"
end

require "active_support/testing/time_helpers"
require "delegate"

# Records model-selected tool arguments and real handler results without replacing the tool loop.
class EvalToolRecorder < SimpleDelegator
  attr_reader :tool_calls

  def initialize(provider)
    super(provider)
    @tool_calls = []
  end

  def chat_with_tools(**options)
    handler = options.fetch(:tool_handler)
    recorded_handler = ->(name, arguments) do
      result = handler.call(name, arguments)
      @tool_calls << { name: name, arguments: arguments.deep_dup, result: result }
      result
    end
    __getobj__.chat_with_tools(**options.merge(tool_handler: recorded_handler))
  end
end

class CustomerReplyHarness
  include ActiveSupport::Testing::TimeHelpers

  def run(business:, question:, current_time:, platform:, provider:, booking: nil)
    config = ActiveRecord::Base.connection_db_config
    unless Rails.env.test? && config.database == "dashi_public_ai_eval" &&
        %w[127.0.0.1 localhost ::1].include?(config.configuration_hash[:host])
      raise "Harness requires the local dashi_public_ai_eval database in RAILS_ENV=test"
    end
    unless ActiveJob::Base.queue_adapter.is_a?(ActiveJob::QueueAdapters::TestAdapter)
      raise "Harness requires the test job adapter"
    end

    result = nil
    travel_to(Time.iso8601(current_time)) do
      ActiveRecord::Base.transaction(requires_new: true) do
        # Whitelist source fields: references, examples, and rubrics never reach Brain.
        record = Business.create!(business.slice("name", "timezone", "knowledge_base", "temporary_notes"))
        if booking
          booking.fetch("resources").each do |attributes|
            record.bookable_resources.create!(attributes.slice("name", "service_type", "duration_minutes").merge(active: true))
          end
          booking.fetch("bookings", []).each do |attributes|
            record.bookings.create!(
              bookable_resource: record.bookable_resources.find_by!(name: attributes.fetch("resource")),
              customer_name: attributes.fetch("customer"), status: :confirmed,
              starts_at: Time.iso8601(attributes.fetch("starts_at")),
              ends_at: Time.iso8601(attributes.fetch("ends_at"))
            )
          end
          provider = EvalToolRecorder.new(provider)
        end
        conversation = record.conversations.create!(
          platform: platform, conversation_type: :direct_message,
          platform_conversation_id: SecureRandom.uuid
        )
        message = conversation.messages.create!(
          direction: :inbound, content: question, status: :pending_draft,
          platform_message_id: SecureRandom.uuid
        )
        Brain.new(provider: provider).handle_inbound(message)
        message.reload
        result = { answer: message.ai_draft, model: message.ai_provider, status: message.status }
        result.merge!(tool_calls: provider.tool_calls, booking_params: message.booking_params) if booking
        # No commit means no Message broadcasts, notifications, or persisted usage rows.
        raise ActiveRecord::Rollback
      end
    end
    result
  end
end

if $PROGRAM_NAME == __FILE__
  require "yaml"
  require "json"
  gold = YAML.safe_load_file(File.join(__dir__, "gold.yml"))
  abort "Gold must be approved" unless gold.fetch("review_status") == "approved"
  abort "Only empty history is supported" unless gold.fetch("history").empty?
  ActiveJob::Base.queue_adapter = :test
  harness = CustomerReplyHarness.new
  results = gold.fetch("cases").map do |test|
    provider = AI::Providers::MockProvider.new
    provider.stub_next("Offline harness check. [CONFIDENCE: HIGH]")
    harness.run(
      business: gold.fetch("business"), question: test.fetch("question"),
      current_time: gold.fetch("current_time"), platform: gold.fetch("platform"), provider: provider
    ).merge(case_id: test.fetch("id"))
  end
  puts JSON.pretty_generate(results)
end
