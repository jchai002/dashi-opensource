class AddDraftFeedbackToMessages < ActiveRecord::Migration[8.1]
  def change
    add_column :messages, :draft_feedback, :text
  end
end
