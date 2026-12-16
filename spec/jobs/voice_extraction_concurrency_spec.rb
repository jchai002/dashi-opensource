# Verifies PostgreSQL lock compatibility with real concurrent connections:
# background model latency must not block new text or voice message persistence.
require "rails_helper"
require "timeout"

RSpec.describe "Voice extraction concurrency" do
  include ActiveJob::TestHelper
  self.use_transactional_tests = false

  it "saves new text and voice messages while extraction is waiting on its model" do
    user = create(:user)
    business = create(:business, user: user, onboarded_at: nil, knowledge_base: "", temporary_notes: "")
    started = Queue.new
    release = Queue.new
    response = AI::Response.new(text: "NONE", model: "mock", latency_ms: 0, input_tokens: 0, output_tokens: 0, cost_cents: 0)
    provider = instance_double(AI::Providers::MockProvider)
    calls = 0
    allow(provider).to receive(:draft) do
      calls += 1
      if calls == 1
        started << true
        release.pop
      end
      response
    end
    extractor = OnboardingAgentService.new(provider: provider)
    worker = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        extractor.extract_knowledge(Business.find(business.id), confirmed_content: "Some owner speech")
      end
    end
    Timeout.timeout(3) { started.pop }
    ActiveRecord::Base.transaction do
      ActiveRecord::Base.connection.execute("SET LOCAL lock_timeout = '500ms'")
      expect do
        business.assistant_messages.create!(role: "user", channel: "web", content: "Typing while extraction is in progress")
        Onboarding::VoiceTranscriptService.new.save(user: user, business: business, content: "Another voice turn", turn_id: SecureRandom.uuid)
      end.not_to raise_error
    end
    expect(worker.alive?).to be(true) # Model remains blocked; message writes did not wait for it.
  ensure
    release << true if release
    worker&.join(3)
    worker&.value unless worker&.alive?
    business&.destroy!
    user&.destroy!
    clear_enqueued_jobs
  end
end
