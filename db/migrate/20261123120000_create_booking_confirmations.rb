# Stores a durable confirmation outbox in the same transaction as approved booking changes.
class CreateBookingConfirmations < ActiveRecord::Migration[8.1]
  def change
    create_table :booking_confirmations do |t|
      t.references :message, null: false, foreign_key: true, index: { unique: true }
      t.text :body, null: false
      t.jsonb :booking_ids, null: false, default: []
      t.string :status, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :next_attempt_at, null: false
      t.datetime :claimed_at
      t.datetime :delivered_at
      t.string :remote_message_id
      t.string :error_type
      t.timestamps
    end
    add_index :booking_confirmations, [:status, :next_attempt_at]
    add_check_constraint :booking_confirmations,
      "status IN ('pending', 'sending', 'sent', 'failed', 'unknown')", name: "booking_confirmation_status"
  end
end
