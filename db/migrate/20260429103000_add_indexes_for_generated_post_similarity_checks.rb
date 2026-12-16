class AddIndexesForGeneratedPostSimilarityChecks < ActiveRecord::Migration[8.1]
  disable_ddl_transaction!

  def change
    add_index :generated_posts,
      [:business_id, :platform, :created_at],
      name: "idx_generated_posts_on_business_platform_created_at",
      algorithm: :concurrently,
      if_not_exists: true

    add_index :post_media_items,
      [:media_item_id, :generated_post_id],
      name: "idx_post_media_items_on_media_item_and_post",
      algorithm: :concurrently,
      if_not_exists: true

    add_index :media_items,
      [:business_id, :times_posted, :times_selected, :created_at],
      order: { created_at: :desc },
      name: "idx_media_items_on_business_usage",
      algorithm: :concurrently,
      if_not_exists: true
  end
end
