# Adds subscription metadata and monthly category-aware usage tracking.
class AddBillingLimitsAndUsageEvents < ActiveRecord::Migration[8.1]
  def change
    remove_column :businesses, :daily_ai_limit, :integer, default: 100, null: false

    change_table :businesses, bulk: true do |t|
      t.string :plan_tier, null: false, default: "free"
      t.string :subscription_status, null: false, default: "free"
      t.string :stripe_customer_id
      t.string :stripe_subscription_id
      t.string :stripe_price_id
      t.datetime :trial_ends_at
      t.datetime :billing_period_started_at
      t.datetime :billing_period_ends_at
      t.integer :monthly_ai_inbox_responses_limit, null: false, default: 50
      t.integer :monthly_ai_content_actions_limit, null: false, default: 5
      t.integer :monthly_ai_content_actions_extra, null: false, default: 0
      t.integer :ai_inbox_fair_use_limit, null: false, default: 0
      t.boolean :ai_inbox_fair_use_override, null: false, default: false
      t.boolean :billing_limits_overridden, null: false, default: false
    end

    add_index :businesses, :plan_tier
    add_index :businesses, :subscription_status
    add_index :businesses, :stripe_customer_id
    add_index :businesses, :stripe_subscription_id, unique: true

    create_table :billing_usage_events do |t|
      t.references :business, null: false, foreign_key: true
      t.string :category, null: false
      t.integer :quantity, null: false, default: 1
      t.string :source, null: false
      t.string :reference_type
      t.bigint :reference_id
      t.jsonb :metadata, null: false, default: {}
      t.datetime :created_at, null: false
    end

    add_index :billing_usage_events, [:business_id, :category, :created_at],
      name: "index_billing_usage_events_on_business_category_time"
    add_index :billing_usage_events, [:reference_type, :reference_id],
      name: "index_billing_usage_events_on_reference"
  end
end
