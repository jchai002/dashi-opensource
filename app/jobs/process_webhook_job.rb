# Pipeline step 1: Routes incoming webhook payloads to the right inbound adapter.
# Enqueued by webhook controllers (Facebook, Instagram) immediately on receipt.
# Delays DraftResponseJob by BATCH_WINDOW so rapid-fire messages from the same
# customer get batched into a single AI draft instead of separate responses.
class ProcessWebhookJob < ApplicationJob
  queue_as :default

  BATCH_WINDOW = 10.seconds

  def perform(business_id, platform, payload, webhook_type = "dm")
    business = Business.find(business_id)

    adapter = case [platform, webhook_type]
              when ["facebook", "dm"]      then Inbound::FacebookAdapter.new
              when ["instagram", "dm"]     then Inbound::InstagramAdapter.new
              when ["facebook", "comment"] then Inbound::FacebookCommentAdapter.new
              when ["instagram", "comment"] then Inbound::InstagramCommentAdapter.new
              else raise ArgumentError, "Unknown platform/type: #{platform}/#{webhook_type}"
              end

    messages = adapter.process(business, payload)

    messages.each do |message|
      # Delay drafting to batch rapid-fire customer messages into one response
      DraftResponseJob.set(wait: BATCH_WINDOW).perform_later(message.id) if message.unprocessed?
    end
  end
end
