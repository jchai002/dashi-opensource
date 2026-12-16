# Serializes onboarding assistant messages for the mobile chat flow.
module Mobile
  class AssistantMessageSerializer < BaseSerializer
    def initialize(message)
      @message = message
    end

    def as_json
      parts = AssistantMessageDisplay.parts(message.content)

      {
        id: message.id,
        role: message.role,
        content: message.content,
        display_text: parts[:text],
        channel: message.channel,
        tool_data: message.tool_data || {},
        attachment_summary: {
          document_count: parts[:document_count],
          website_count: parts[:url_count]
        },
        created_at: timestamp(message.created_at),
        updated_at: timestamp(message.updated_at)
      }
    end

    private

    attr_reader :message
  end
end
