class AddOnboardedAtToBusinesses < ActiveRecord::Migration[8.1]
  def change
    add_column :businesses, :onboarded_at, :datetime
  end
end
