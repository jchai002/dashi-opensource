# Reuses the existing booking outbox for versioned customer replies, preserving all stored outcomes.
class GeneralizeOutboundDeliveries < ActiveRecord::Migration[8.1]
  def change
    rename_table :booking_confirmations, :outbound_deliveries
    rename_column :outbound_deliveries, :remote_message_id, :remote_reference
    add_column :outbound_deliveries, :purpose, :string, null: false, default: "customer_reply"
    add_column :outbound_deliveries, :version, :integer, null: false, default: 1
    add_column :outbound_deliveries, :notify_owner, :boolean, null: false, default: true
    remove_index :outbound_deliveries, :message_id, unique: true
    add_index :outbound_deliveries, [:message_id, :purpose, :version], unique: true
    add_column :messages, :reply_version, :integer, null: false, default: 1
  end
end
