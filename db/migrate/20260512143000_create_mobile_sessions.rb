# Creates bearer-token sessions for the future mobile app without touching web sessions.
class CreateMobileSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :mobile_sessions do |t|
      t.references :user, null: false, foreign_key: true
      t.string :token_digest, null: false
      t.string :device_name
      t.string :user_agent
      t.datetime :last_used_at
      t.datetime :revoked_at

      t.timestamps
    end

    add_index :mobile_sessions, :token_digest, unique: true
    add_index :mobile_sessions, [:user_id, :revoked_at]
  end
end
