# Squashed migration — all tables as of 2026-03-25.
# Previous migrations consolidated into a single file.
class InitialSchema < ActiveRecord::Migration[8.1]
  def change
    create_table "ai_usage_logs" do |t|
      t.string "ai_provider"
      t.bigint "business_id", null: false
      t.string "caller", null: false
      t.float "cost_cents"
      t.integer "input_tokens"
      t.integer "latency_ms"
      t.integer "output_tokens"
      t.datetime "created_at", null: false
      t.index ["business_id", "created_at"]
      t.index ["business_id"]
    end

    create_table "assistant_messages" do |t|
      t.bigint "business_id", null: false
      t.string "channel", default: "web", null: false
      t.text "content", null: false
      t.string "role", null: false
      t.jsonb "tool_data"
      t.timestamps
      t.index ["business_id"]
    end

    create_table "bookable_resources" do |t|
      t.boolean "active", default: true, null: false
      t.bigint "business_id", null: false
      t.integer "duration_minutes"
      t.string "name", null: false
      t.string "service_type"
      t.timestamps
      t.index "business_id, lower((name)::text)", name: "index_bookable_resources_on_business_id_lower_name", unique: true
      t.index ["business_id"]
    end

    create_table "bookings" do |t|
      t.bigint "bookable_resource_id"
      t.string "booked_by", default: "ai"
      t.bigint "business_id", null: false
      t.bigint "conversation_id"
      t.string "customer_contact"
      t.string "customer_name"
      t.datetime "ends_at", null: false
      t.text "notes"
      t.datetime "starts_at", null: false
      t.integer "status", default: 0, null: false
      t.timestamps
      t.index ["bookable_resource_id", "starts_at", "ends_at"], name: "index_bookings_on_resource_and_time_range"
      t.index ["bookable_resource_id"]
      t.index ["business_id", "starts_at"]
      t.index ["business_id"]
      t.index ["conversation_id"]
    end

    create_table "businesses" do |t|
      t.integer "auto_reply_facebook", default: 0, null: false
      t.integer "auto_reply_google", default: 0, null: false
      t.integer "auto_reply_instagram", default: 0, null: false
      t.integer "daily_ai_limit", default: 100, null: false
      t.text "knowledge_base"
      t.string "name"
      t.string "notification_address"
      t.string "notification_channel", default: "sms"
      t.string "owner_name"
      t.string "preferred_language", default: "en"
      t.string "sms_number"
      t.bigint "telegram_chat_id"
      t.string "telegram_link_token"
      t.datetime "telegram_linked_at"
      t.text "temporary_notes"
      t.string "timezone"
      t.bigint "user_id"
      t.string "whatsapp_number"
      t.datetime "whatsapp_session_expires_at"
      t.timestamps
      t.index ["telegram_chat_id"]
      t.index ["telegram_link_token"], unique: true
      t.index ["user_id"]
    end

    create_table "content_adaptations" do |t|
      t.float "ai_cost_cents"
      t.integer "ai_input_tokens"
      t.integer "ai_latency_ms"
      t.integer "ai_output_tokens"
      t.string "ai_provider"
      t.bigint "cross_post_id", null: false
      t.jsonb "hashtags", default: []
      t.text "owner_edited_text"
      t.string "platform_post_id"
      t.text "post_body"
      t.string "post_url"
      t.datetime "posted_at"
      t.text "publish_error"
      t.string "publish_method"
      t.boolean "publishing", default: false
      t.integer "status", default: 0, null: false
      t.string "target_platform", null: false
      t.string "title"
      t.timestamps
      t.index ["cross_post_id", "target_platform"], name: "idx_adaptations_on_item_and_platform", unique: true
      t.index ["cross_post_id"]
    end

    create_table "conversations" do |t|
      t.bigint "business_id", null: false
      t.integer "conversation_type", default: 0, null: false
      t.string "customer_name"
      t.string "customer_platform_id"
      t.string "platform"
      t.string "platform_conversation_id"
      t.text "post_content"
      t.string "post_platform_id"
      t.integer "status", default: 0
      t.timestamps
      t.index ["business_id"]
      t.index ["platform", "platform_conversation_id"], unique: true
    end

    create_table "cross_posts" do |t|
      t.float "ai_cost_cents"
      t.integer "ai_input_tokens"
      t.integer "ai_latency_ms"
      t.integer "ai_output_tokens"
      t.string "ai_provider"
      t.bigint "business_id", null: false
      t.jsonb "media_paths", default: []
      t.jsonb "parsed_content", default: {}
      t.integer "post_type", default: 0, null: false
      t.jsonb "raw_data", default: {}
      t.string "source_platform", null: false
      t.string "source_url"
      t.integer "status", default: 0, null: false
      t.timestamps
      t.index ["business_id", "created_at"]
      t.index ["business_id"]
      t.index ["source_platform"]
    end

    create_table "generated_posts" do |t|
      t.float "ai_cost_cents"
      t.integer "ai_input_tokens"
      t.integer "ai_latency_ms"
      t.integer "ai_output_tokens"
      t.string "ai_provider"
      t.string "aspect_ratio", default: "9:16"
      t.bigint "business_id", null: false
      t.jsonb "content_spec", default: {}
      t.integer "content_type", default: 1, null: false
      t.string "external_job_id"
      t.string "hashtags", default: [], array: true
      t.string "music_track"
      t.text "owner_feedback"
      t.jsonb "photo_analysis", default: []
      t.string "platform", null: false
      t.string "platform_post_id"
      t.text "post_body"
      t.string "post_url"
      t.datetime "posted_at"
      t.integer "prompt_mode", default: 0, null: false
      t.text "publish_error"
      t.string "publish_method"
      t.boolean "publishing", default: false
      t.integer "render_duration_ms"
      t.integer "source", default: 0, null: false
      t.integer "status", default: 0, null: false
      t.string "title"
      t.text "user_prompt"
      t.timestamps
      t.index ["business_id", "created_at"]
      t.index ["business_id"]
      t.index ["platform"]
    end

    create_table "kb_suggestions" do |t|
      t.bigint "business_id", null: false
      t.text "final_text"
      t.bigint "message_id", null: false
      t.text "original_draft"
      t.integer "status", default: 0, null: false
      t.text "suggested_update"
      t.integer "suggestion_type", default: 0, null: false
      t.timestamps
      t.index ["business_id"]
      t.index ["message_id"]
    end

    create_table "media_items" do |t|
      t.jsonb "ai_analysis", default: {}
      t.datetime "analyzed_at"
      t.bigint "business_id", null: false
      t.string "checksum"
      t.integer "media_type", default: 0, null: false
      t.jsonb "platform_post_counts", default: {}
      t.integer "source", default: 0, null: false
      t.integer "times_posted", default: 0, null: false
      t.integer "times_selected", default: 0, null: false
      t.timestamps
      t.index ["business_id", "checksum"], unique: true
      t.index ["business_id"]
    end

    create_table "messages" do |t|
      t.float "ai_cost_cents"
      t.text "ai_draft"
      t.integer "ai_input_tokens"
      t.integer "ai_latency_ms"
      t.integer "ai_output_tokens"
      t.string "ai_provider"
      t.datetime "approved_at"
      t.jsonb "booking_params"
      t.float "confidence_score"
      t.text "content"
      t.bigint "conversation_id", null: false
      t.integer "direction", default: 0
      t.boolean "draft_edited", default: false
      t.datetime "notified_at"
      t.text "original_ai_draft"
      t.text "owner_raw_input"
      t.text "owner_response"
      t.string "parent_platform_id"
      t.string "platform_message_id"
      t.integer "status", default: 0
      t.timestamps
      t.index ["conversation_id", "created_at"]
      t.index ["conversation_id"]
    end

    create_table "platform_connections" do |t|
      t.bigint "business_id", null: false
      t.string "connection_type", default: "manual", null: false
      t.text "credentials_blob"
      t.boolean "default_posting_target", default: false, null: false
      t.datetime "last_polled_at"
      t.boolean "monitored", default: false, null: false
      t.string "platform", null: false
      t.string "platform_asset_id", null: false
      t.boolean "publishing_enabled", default: false
      t.string "status", default: "active", null: false
      t.timestamps
      t.index ["business_id", "platform"]
      t.index ["business_id"]
      t.index ["platform", "platform_asset_id"], unique: true
    end

    create_table "post_media_items" do |t|
      t.bigint "generated_post_id", null: false
      t.bigint "media_item_id", null: false
      t.integer "position", default: 0, null: false
      t.timestamps
      t.index ["generated_post_id", "media_item_id"], unique: true
      t.index ["generated_post_id"]
      t.index ["media_item_id"]
    end

    create_table "users" do |t|
      t.boolean "admin", default: false, null: false
      t.string "avatar_url"
      t.string "confirmation_token"
      t.datetime "confirmed_at"
      t.string "email", null: false
      t.string "locale", default: "en", null: false
      t.string "name"
      t.string "password_digest"
      t.string "provider", null: false
      t.datetime "reset_password_sent_at"
      t.string "reset_password_token"
      t.string "uid", null: false
      t.string "unconfirmed_email"
      t.timestamps
      t.index ["confirmation_token"], unique: true
      t.index ["email"], unique: true
      t.index ["provider", "uid"], unique: true
      t.index ["reset_password_token"], unique: true
    end

    add_foreign_key "ai_usage_logs", "businesses"
    add_foreign_key "assistant_messages", "businesses"
    add_foreign_key "bookable_resources", "businesses"
    add_foreign_key "bookings", "bookable_resources"
    add_foreign_key "bookings", "businesses"
    add_foreign_key "bookings", "conversations"
    add_foreign_key "businesses", "users"
    add_foreign_key "content_adaptations", "cross_posts"
    add_foreign_key "conversations", "businesses"
    add_foreign_key "cross_posts", "businesses"
    add_foreign_key "generated_posts", "businesses"
    add_foreign_key "kb_suggestions", "businesses"
    add_foreign_key "kb_suggestions", "messages"
    add_foreign_key "media_items", "businesses"
    add_foreign_key "messages", "conversations"
    add_foreign_key "platform_connections", "businesses"
    add_foreign_key "post_media_items", "generated_posts"
    add_foreign_key "post_media_items", "media_items"
  end
end
