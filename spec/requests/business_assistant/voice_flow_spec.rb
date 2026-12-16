# Exercises the real web controllers, extraction service and shared database
# history. Only model responses and Google token provisioning are substituted.
require "rails_helper"

RSpec.describe "Voice onboarding infrastructure flow", type: :request do
  include ActiveJob::TestHelper

  let(:user) { create(:user) }
  let!(:business) { create(:business, user: user, onboarded_at: nil, knowledge_base: "", temporary_notes: "") }
  let(:provider) { AI::Providers::MockProvider.new }

  def model_response(text)
    AI::Response.new(text: text, model: "synthetic", latency_ms: 1, input_tokens: 1, output_tokens: 1, cost_cents: 0)
  end

  before do
    sign_in(user)
    allow(Brain).to receive(:default_provider).and_return(provider)
    allow(provider).to receive(:draft).and_return(model_response("## Hours\nMon–Fri 9–5"), model_response("- Closed November 13, 2026"))
  end

  it "persists both voice roles, extracts owner facts, deduplicates retries, then carries context to text and back to voice" do
    id = SecureRandom.uuid
    payload = { turn_id: id, content: "Mon–Fri 9–5; closed November 13, 2026.", assistant_content: "What about Saturdays?" }
    post business_assistant_voice_transcripts_path, params: payload, as: :json
    expect(response).to have_http_status(:created)
    expect(response.parsed_body.fetch("stream")).to include('target="messages"')
    expect(provider).not_to have_received(:draft)
    perform_enqueued_jobs(only: ExtractKnowledgeJob)
    expect(business.reload.knowledge_base).to include("Mon–Fri 9–5")
    expect(business.temporary_notes).to include("November 13")
    expect(business.assistant_messages.chronological.pluck(:role)).to eq(%w[user assistant])
    post business_assistant_voice_transcripts_path, params: payload, as: :json
    expect(response).to have_http_status(:created)
    expect(provider).to have_received(:draft).twice
    expect(business.assistant_messages.count).to eq(2)

    expect(provider).to receive(:chat).with(hash_including(messages: include(
      { role: "user", content: payload[:content] },
      { role: "assistant", content: payload[:assistant_content] },
      { role: "user", content: "Saturdays are by appointment." }
    ))).and_return(model_response("And Sundays?"))
    post business_assistant_path, params: { content: "Saturdays are by appointment." }, headers: { "Accept" => "text/vnd.turbo-stream.html" }
    expect(response).to have_http_status(:ok)
    expect(business.assistant_messages.count).to eq(4)

    live = instance_double(AI::Providers::GeminiLiveProvider, model: "gemini-3.8-live")
    allow(AI::ProviderFactory).to receive(:live_provider).and_return(live)
    expect(live).to receive(:provision) do |setup:, **|
      prompt = setup.fetch(:systemInstruction).fetch(:parts).first.fetch(:text)
      expect(prompt).to include(payload[:content], "What about Saturdays?", "Saturdays are by appointment.", "And Sundays?")
      "auth_tokens/synthetic"
    end
    post business_assistant_voice_sessions_path, as: :json
    expect(response).to have_http_status(:created)
    expect(response.headers["Cache-Control"]).to eq("no-store")
  end

  it "keeps voice history but rolls back facts if background extraction fails" do
    calls = 0
    allow(provider).to receive(:draft) do
      calls += 1
      raise "synthetic failure with private details" if calls == 2
      model_response("## Hours\nMon–Fri 9–5")
    end
    post business_assistant_voice_transcripts_path, params: { turn_id: SecureRandom.uuid, content: "Mon–Fri 9–5", assistant_content: "And weekends?" }, as: :json
    expect(response).to have_http_status(:created)
    expect { perform_enqueued_jobs(only: ExtractKnowledgeJob) }.to raise_error("synthetic failure with private details")
    expect(response.body).not_to include("private details")
    expect(business.assistant_messages.count).to eq(2)
    expect(business.reload.knowledge_base).to eq("")
    expect(business.temporary_notes).to eq("")
  end
end
