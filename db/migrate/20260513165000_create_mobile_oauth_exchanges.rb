# Creates one-time OAuth exchange codes for native mobile sign-in.
class CreateMobileOauthExchanges < ActiveRecord::Migration[8.1]
  def change
    create_table :mobile_oauth_exchanges do |t|
      t.references :user, null: false, foreign_key: true
      t.string :code_digest, null: false
      t.string :provider, null: false
      t.string :redirect_uri, null: false
      t.string :device_name
      t.string :user_agent
      t.datetime :expires_at, null: false
      t.datetime :consumed_at

      t.timestamps
    end

    add_index :mobile_oauth_exchanges, :code_digest, unique: true
    add_index :mobile_oauth_exchanges, [:user_id, :consumed_at]
    add_index :mobile_oauth_exchanges, :expires_at
  end
end
