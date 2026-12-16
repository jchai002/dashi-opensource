# Prevent duplicate cross posts from the same source URL within a business.
# The Chrome extension can fire duplicate requests — this catches any that
# slip past the application-level check in ContentBridgeController#parse.
class AddUniqueIndexOnCrossPostSourceUrl < ActiveRecord::Migration[8.1]
  def change
    add_index :cross_posts, [:business_id, :source_url], unique: true, name: "index_cross_posts_on_business_and_source_url"
  end
end
