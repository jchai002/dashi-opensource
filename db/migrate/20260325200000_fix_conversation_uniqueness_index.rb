# Fix conversation uniqueness: scope to business_id so different businesses
# can have conversations with the same platform_conversation_id.
class FixConversationUniquenessIndex < ActiveRecord::Migration[8.0]
  def change
    remove_index :conversations, [:platform, :platform_conversation_id],
                 unique: true,
                 name: "index_conversations_on_platform_and_platform_conversation_id"

    add_index :conversations, [:business_id, :platform, :platform_conversation_id],
              unique: true,
              name: "index_conversations_on_business_platform_convo_id"
  end
end
