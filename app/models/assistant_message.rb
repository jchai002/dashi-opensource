# Stores messages from the Dashi assistant conversation. Each message is
# from the owner ("user") or Dashi ("assistant"). Used across both web UI
# and text channels (SMS/WhatsApp/Telegram).
class AssistantMessage < ApplicationRecord
  belongs_to :business

  validates :role, inclusion: { in: %w[user assistant] }
  validates :content, presence: true

  scope :chronological, -> { order(:created_at, :id) }

  # Shared text/voice prompts must not assume interrupted speech was fully heard.
  def conversation_content
    if role == "assistant" && channel == "voice" && tool_data.is_a?(Hash) && tool_data["voice_interrupted"]
      "#{content}\n[Voice response interrupted; some of this transcript may not have been heard.]"
    else
      content
    end
  end
end
