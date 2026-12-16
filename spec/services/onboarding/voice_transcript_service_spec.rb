# Checks owner-only extraction, atomic rollback, and duplicate-submit protection
# using the real extraction service with synthetic provider responses.
require "rails_helper"

RSpec.describe Onboarding::VoiceTranscriptService do
  include ActiveSupport::Testing::TimeHelpers
  include ActiveJob::TestHelper
  let(:user) { create(:user) }
  let(:business) { create(:business, user: user, onboarded_at: nil, knowledge_base: "", temporary_notes: "") }
  let(:provider) { instance_double(AI::Providers::MockProvider) }
  let(:extractor) { OnboardingAgentService.new(provider: provider) }
  subject(:service) { described_class.new }

  def response(text)
    AI::Response.new(text: text, model: "mock", input_tokens: 1, output_tokens: 1, cost_cents: 0, latency_ms: 1)
  end

  before do
    allow(OnboardingAgentService).to receive(:new).and_return(extractor)
    allow(provider).to receive(:draft).and_return(response("## Hours\n9–5"), response("- Closed November 12, 2026"))
  end

  def save(content = "We open 9–5. Closed November 12, 2026.")
    message = service.save(user: user, business: business, content: content)
    perform_enqueued_jobs(only: ExtractKnowledgeJob)
    message
  end

  it "saves confirmed owner text, updates KB/TN, and excludes generated suggestions and old history" do
    create(:assistant_message, business: business, role: "assistant", content: "What are your opening hours?")
    create(:assistant_message, business: business, role: "user", content: "OLD HISTORY")
    message = save
    expect(message).to have_attributes(role: "user", channel: "voice", content: "We open 9–5. Closed November 12, 2026.")
    expect(business.reload.knowledge_base).to eq("## Hours\n9–5")
    expect(business.temporary_notes).to include("Closed November 12")
    expect(provider).to have_received(:draft).with(hash_including(prompt: include(message.content))).twice
    expect(provider).to have_received(:draft).with(hash_including(prompt: include("What are your opening hours?", "CONTEXT ONLY"))).twice
    expect(provider).not_to have_received(:draft).with(hash_including(prompt: include("OLD HISTORY")))
    expect(business.assistant_messages.where(role: "assistant").count).to eq(1)
    expect(business.onboarded_at).to be_nil
  end

  it "returns the same message on an immediate duplicate without extracting again" do
    first = save
    expect(save.id).to eq(first.id)
    expect(business.assistant_messages.count).to eq(1)
    expect(provider).to have_received(:draft).twice
    expect(business.reload.temporary_notes.scan("Closed November 12").length).to eq(1)
  end

  it "deduplicates turn IDs even when extraction runs much later" do
    id = SecureRandom.uuid
    first = service.save(user: user, business: business, content: "Hours", turn_id: id)
    travel_to(20.seconds.from_now) do
      duplicate = service.save(user: user, business: business, content: "Hours", turn_id: id)
      expect(duplicate.id).to eq(first.id)
    end
    expect(provider).not_to have_received(:draft)
  end

  it "does not claim a successful save when extraction cannot be queued" do
    allow(ExtractKnowledgeJob).to receive(:perform_later).and_return(false)
    expect { service.save(user: user, business: business, content: "Hours") }.to raise_error(ActiveJob::EnqueueError)
    expect(business.assistant_messages.reload).to be_empty
    expect(provider).not_to have_received(:draft)
  end

  it "keeps saved speech but rolls back facts if background extraction fails, and allows job retry" do
    allow(provider).to receive(:draft).and_return(response("## Hours\n9–5"))
    calls = 0
    allow(provider).to receive(:draft) do
      calls += 1
      raise "synthetic extraction failure" if calls == 2
      response("## Hours\n9–5")
    end
    expect { save }.to raise_error("synthetic extraction failure")
    expect(business.assistant_messages.reload.count).to eq(1)
    expect(business.reload.knowledge_base).to eq("")
    expect(business.temporary_notes).to eq("")
    allow(provider).to receive(:draft).and_return(response("## Hours\n9–5"), response("NONE"))
    ExtractKnowledgeJob.perform_now(business.id, voice_message_id: business.assistant_messages.sole.id)
    expect(business.reload.knowledge_base).to include("9–5")
    expect(business.assistant_messages.count).to eq(1)
  end

  it "merges against the existing KB rather than replacing unrelated facts" do
    business.update!(knowledge_base: "## About\nBakery")
    expect(KbMerger).to receive(:merge).with("## About\nBakery", "## Hours\n9–5", business: business, caller_tag: "onboarding_agent.kb_merge")
      .and_return("## About\nBakery\n## Hours\n9–5")
    save
    expect(business.reload.knowledge_base).to include("Bakery", "9–5")
  end

  ["A", "uh...", "Um, ah.", "..."].each do |fragment|
    it "keeps facts unchanged when the model returns NONE for #{fragment.inspect}" do
      business.update!(knowledge_base: "## About\nA bakery", temporary_notes: "Existing note")
      create(:assistant_message, business: business, content: "What are your menu highlights?")
      allow(provider).to receive(:draft).and_return(response("NONE"))
      expect(KbMerger).not_to receive(:merge)
      message = save(fragment)
      expect(message.content).to eq(fragment)
      expect(provider).to have_received(:draft).twice
      expect(business.reload.knowledge_base).to eq("## About\nA bakery")
      expect(business.temporary_notes).to eq("Existing note")
    end
  end

  it "passes the preceding reservation question as context, not the new generated reply" do
    create(:assistant_message, business: business, content: "Do customers need reservations, or is it walk-in only?")
    service.save(user: user, business: business, content: "Mostly walking. No reservations needed.", assistant_content: "Do you offer delivery?")
    perform_enqueued_jobs(only: ExtractKnowledgeJob)
    expect(provider).to have_received(:draft).with(hash_including(prompt: include(
      "Do customers need reservations, or is it walk-in only?", "CONTEXT ONLY", "Mostly walking. No reservations needed."
    ))).twice
    expect(provider).to have_received(:draft).with(hash_including(system: include(
      "only new owner evidence", "not evidence of how customers travel", "return exactly NONE"
    ))).twice
    expect(provider).not_to have_received(:draft).with(hash_including(prompt: include("Do you offer delivery?")))
  end

  it "skips an interrupted assistant question when finding the context" do
    create(:assistant_message, business: business, content: "What are your menu highlights?")
    create(:assistant_message, business: business, channel: "voice", content: "Could you share some of your", tool_data: { "voice_interrupted" => true })
    save("We sell muffins")
    expect(provider).to have_received(:draft).with(hash_including(prompt: include("What are your menu highlights?"))).twice
    expect(provider).not_to have_received(:draft).with(hash_including(prompt: include("Could you share some of your")))
  end

  ["No", "9", "San Leandro", "无"].each do |answer|
    it "still extracts useful short answer #{answer.inspect}" do
      save(answer)
      expect(provider).to have_received(:draft).twice
    end
  end

  it "preserves About exactly when a merge changes it without an extracted About update" do
    business.update!(knowledge_base: "## About\nA fictional bakery.\n\n## Hours\n8–4")
    allow(KbMerger).to receive(:merge).and_return("## About\nA\n\n## Hours\n9–5")
    save("Hours are now nine to five")
    expect(business.reload.knowledge_base).to eq("## About\nA fictional bakery.\n\n## Hours\n9–5")
  end

  it "does not create an unsupported About section for a location update" do
    allow(provider).to receive(:draft).and_return(response("## Location\nSan Leandro"), response("NONE"))
    business.update!(knowledge_base: "## Hours\n8–4")
    allow(KbMerger).to receive(:merge).and_return("## About\nA\n\n## Location\nSan Leandro\n\n## Hours\n8–4")
    save("San Leandro")
    expect(business.reload.knowledge_base).not_to include("## About")
    expect(business.knowledge_base).to include("San Leandro", "8–4")
  end

  it "accepts a short identity when the model interprets it as an About update" do
    business.update!(knowledge_base: "## About\nA fictional bakery.\n\n## Hours\n8–4")
    create(:assistant_message, business: business, content: "What is the business called?")
    update = "## About\nA\n\n## Hours\n9–5"
    allow(provider).to receive(:draft).and_return(response(update), response("NONE"))
    allow(KbMerger).to receive(:merge).and_return(update)
    save("A")
    expect(business.reload.knowledge_base).to eq(update)
    expect(provider).to have_received(:draft).with(hash_including(
      prompt: include("What is the business called?", "User: A"),
      system: include("Do not reject or accept an answer just because of its length or a word list")
    )).once
  end

  it "allows a substantive explicit identity update and preserves other sections" do
    business.update!(knowledge_base: "## About\nA bakery\n\n## Hours\n9–5")
    allow(provider).to receive(:draft).and_return(response("## About\nOur bakery is called Sunrise Bakery."), response("NONE"))
    allow(KbMerger).to receive(:merge).and_return("## About\nOur bakery is called Sunrise Bakery.\n\n## Hours\n9–5")
    save("Our bakery is called Sunrise Bakery")
    expect(business.reload.knowledge_base).to include("Sunrise Bakery", "9–5")
  end

  it "skips KB merging when extraction finds no supported permanent facts" do
    allow(provider).to receive(:draft).and_return(response("NONE"), response("NONE"))
    business.update!(knowledge_base: "## About\nA bakery")
    expect(KbMerger).not_to receive(:merge)
    save("Not sure yet")
    expect(business.reload.knowledge_base).to eq("## About\nA bakery")
  end

  it "records the spoken reply as history but extracts facts only from the owner" do
    message = service.save(user: user, business: business, content: "Hours are nine to five",
      assistant_content: "We could offer a $999 cake. What days?", turn_id: SecureRandom.uuid, interrupted: true)
    perform_enqueued_jobs(only: ExtractKnowledgeJob)
    reply = business.assistant_messages.where(role: "assistant").sole
    expect(reply.tool_data).to include("voice_reply_to" => message.id, "voice_interrupted" => true)
    expect(reply.conversation_content).to include("Voice response interrupted")
    expect(provider).not_to have_received(:draft).with(hash_including(prompt: include("$999")))
  end

  it "deduplicates retries by turn ID but preserves intentional repeated speech in a new turn" do
    id = SecureRandom.uuid
    first = service.save(user: user, business: business, content: "Nine to five", assistant_content: "Which days?", turn_id: id)
    duplicate = service.save(user: user, business: business, content: "Nine to five", assistant_content: "Which days?", turn_id: id)
    expect(duplicate.id).to eq(first.id)
    expect(business.assistant_messages.count).to eq(2)
    # Avoid an additional merge model call when testing the new turn's identity.
    allow(KbMerger).to receive(:merge).and_return("## Hours\n9–5")
    second = service.save(user: user, business: business, content: "Nine to five", turn_id: SecureRandom.uuid)
    expect(second.id).not_to eq(first.id)
  end

  [nil, [], " ", "a" * 16_001].each do |invalid|
    it "rejects invalid transcript #{invalid.class} without model calls" do
      expect { save(invalid) }.to raise_error(described_class::InvalidTranscript)
      expect(provider).not_to have_received(:draft)
    end
  end

  it "rejects another owner's business or completed onboarding" do
    expect { service.save(user: create(:user), business: business, content: "Hours") }.to raise_error(described_class::NotEligible)
    business.update!(onboarded_at: Time.current)
    expect { save }.to raise_error(described_class::NotEligible)
    expect(provider).not_to have_received(:draft)
  end
end
