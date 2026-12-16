# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_11_23_121000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "ai_usage_logs", force: :cascade do |t|
    t.string "ai_provider"
    t.bigint "business_id", null: false
    t.string "caller", null: false
    t.float "cost_cents"
    t.datetime "created_at", null: false
    t.integer "input_tokens"
    t.integer "latency_ms"
    t.integer "output_tokens"
    t.index ["business_id", "created_at"], name: "index_ai_usage_logs_on_business_id_and_created_at"
    t.index ["business_id"], name: "index_ai_usage_logs_on_business_id"
  end

  create_table "assistant_messages", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "channel", default: "web", null: false
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.string "role", null: false
    t.jsonb "tool_data"
    t.datetime "updated_at", null: false
    t.index ["business_id"], name: "index_assistant_messages_on_business_id"
  end

  create_table "billing_usage_events", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "category", null: false
    t.datetime "created_at", null: false
    t.jsonb "metadata", default: {}, null: false
    t.integer "quantity", default: 1, null: false
    t.bigint "reference_id"
    t.string "reference_type"
    t.string "source", null: false
    t.index ["business_id", "category", "created_at"], name: "index_billing_usage_events_on_business_category_time"
    t.index ["business_id"], name: "index_billing_usage_events_on_business_id"
    t.index ["reference_type", "reference_id"], name: "index_billing_usage_events_on_reference"
  end

  create_table "bookable_resources", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.bigint "business_id", null: false
    t.datetime "created_at", null: false
    t.integer "duration_minutes"
    t.string "name", null: false
    t.string "service_type"
    t.datetime "updated_at", null: false
    t.index "business_id, lower((name)::text)", name: "index_bookable_resources_on_business_id_lower_name", unique: true
    t.index ["business_id"], name: "index_bookable_resources_on_business_id"
  end

  create_table "bookings", force: :cascade do |t|
    t.bigint "bookable_resource_id"
    t.string "booked_by", default: "ai"
    t.bigint "business_id", null: false
    t.bigint "conversation_id"
    t.datetime "created_at", null: false
    t.string "customer_contact"
    t.string "customer_name"
    t.datetime "ends_at", null: false
    t.text "notes"
    t.datetime "starts_at", null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["bookable_resource_id", "starts_at", "ends_at"], name: "index_bookings_on_resource_and_time_range"
    t.index ["bookable_resource_id"], name: "index_bookings_on_bookable_resource_id"
    t.index ["business_id", "starts_at"], name: "index_bookings_on_business_id_and_starts_at"
    t.index ["business_id"], name: "index_bookings_on_business_id"
    t.index ["conversation_id"], name: "index_bookings_on_conversation_id"
  end

  create_table "businesses", force: :cascade do |t|
    t.integer "ai_inbox_fair_use_limit", default: 0, null: false
    t.boolean "ai_inbox_fair_use_override", default: false, null: false
    t.integer "auto_reply_facebook", default: 0, null: false
    t.integer "auto_reply_google", default: 0, null: false
    t.integer "auto_reply_instagram", default: 0, null: false
    t.boolean "billing_limits_overridden", default: false, null: false
    t.datetime "billing_period_ends_at"
    t.datetime "billing_period_started_at"
    t.datetime "created_at", null: false
    t.text "knowledge_base"
    t.integer "monthly_ai_content_actions_extra", default: 0, null: false
    t.integer "monthly_ai_content_actions_limit", default: 5, null: false
    t.integer "monthly_ai_inbox_responses_limit", default: 50, null: false
    t.string "name"
    t.string "notification_address"
    t.string "notification_channel", default: "whatsapp"
    t.boolean "notifications_enabled", default: true, null: false
    t.datetime "onboarded_at"
    t.string "owner_name"
    t.string "plan_tier", default: "free", null: false
    t.string "preferred_language", default: "en"
    t.boolean "require_booking_approval", default: false, null: false
    t.string "sms_number"
    t.string "stripe_customer_id"
    t.string "stripe_price_id"
    t.string "stripe_subscription_id"
    t.string "subscription_status", default: "free", null: false
    t.bigint "telegram_chat_id"
    t.string "telegram_link_token"
    t.datetime "telegram_linked_at"
    t.text "temporary_notes"
    t.string "timezone"
    t.datetime "updated_at", null: false
    t.bigint "user_id"
    t.string "whatsapp_number"
    t.datetime "whatsapp_session_expires_at"
    t.index ["plan_tier"], name: "index_businesses_on_plan_tier"
    t.index ["sms_number"], name: "index_businesses_on_sms_number_unique", unique: true, where: "((sms_number IS NOT NULL) AND ((sms_number)::text <> ''::text))"
    t.index ["stripe_customer_id"], name: "index_businesses_on_stripe_customer_id"
    t.index ["stripe_subscription_id"], name: "index_businesses_on_stripe_subscription_id", unique: true
    t.index ["subscription_status"], name: "index_businesses_on_subscription_status"
    t.index ["telegram_chat_id"], name: "index_businesses_on_telegram_chat_id"
    t.index ["telegram_link_token"], name: "index_businesses_on_telegram_link_token", unique: true
    t.index ["user_id"], name: "index_businesses_on_user_id"
    t.index ["whatsapp_number"], name: "index_businesses_on_whatsapp_number_unique", unique: true, where: "((whatsapp_number IS NOT NULL) AND ((whatsapp_number)::text <> ''::text))"
  end

  create_table "content_adaptations", force: :cascade do |t|
    t.float "ai_cost_cents"
    t.integer "ai_input_tokens"
    t.integer "ai_latency_ms"
    t.integer "ai_output_tokens"
    t.string "ai_provider"
    t.datetime "created_at", null: false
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
    t.datetime "updated_at", null: false
    t.index ["cross_post_id", "target_platform"], name: "idx_adaptations_on_item_and_platform", unique: true
    t.index ["cross_post_id"], name: "index_content_adaptations_on_cross_post_id"
  end

  create_table "conversations", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.integer "conversation_type", default: 0, null: false
    t.datetime "created_at", null: false
    t.string "customer_name"
    t.string "customer_platform_id"
    t.string "platform"
    t.string "platform_conversation_id"
    t.text "post_content"
    t.string "post_platform_id"
    t.integer "status", default: 0
    t.datetime "updated_at", null: false
    t.index ["business_id", "platform", "platform_conversation_id"], name: "index_conversations_on_business_platform_convo_id", unique: true
    t.index ["business_id"], name: "index_conversations_on_business_id"
  end

  create_table "cross_posts", force: :cascade do |t|
    t.float "ai_cost_cents"
    t.integer "ai_input_tokens"
    t.integer "ai_latency_ms"
    t.integer "ai_output_tokens"
    t.string "ai_provider"
    t.bigint "business_id", null: false
    t.datetime "created_at", null: false
    t.jsonb "media_paths", default: []
    t.jsonb "parsed_content", default: {}
    t.integer "post_type", default: 0, null: false
    t.jsonb "raw_data", default: {}
    t.string "source_platform", null: false
    t.string "source_url"
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["business_id", "created_at"], name: "index_cross_posts_on_business_id_and_created_at"
    t.index ["business_id", "source_url"], name: "index_cross_posts_on_business_and_source_url", unique: true
    t.index ["business_id"], name: "index_cross_posts_on_business_id"
    t.index ["source_platform"], name: "index_cross_posts_on_source_platform"
  end

  create_table "generated_posts", force: :cascade do |t|
    t.float "ai_cost_cents"
    t.integer "ai_input_tokens"
    t.integer "ai_latency_ms"
    t.integer "ai_output_tokens"
    t.string "ai_provider"
    t.string "aspect_ratio", default: "9:16"
    t.bigint "business_id", null: false
    t.jsonb "content_spec", default: {}
    t.integer "content_type", default: 1, null: false
    t.datetime "created_at", null: false
    t.string "external_job_id"
    t.string "hashtags", default: [], array: true
    t.string "music_track"
    t.bigint "music_track_id"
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
    t.datetime "updated_at", null: false
    t.text "user_prompt"
    t.index ["business_id", "created_at"], name: "index_generated_posts_on_business_id_and_created_at"
    t.index ["business_id", "platform", "created_at"], name: "idx_generated_posts_on_business_platform_created_at"
    t.index ["business_id"], name: "index_generated_posts_on_business_id"
    t.index ["music_track_id"], name: "index_generated_posts_on_music_track_id"
    t.index ["platform"], name: "index_generated_posts_on_platform"
  end

  create_table "kb_suggestions", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.datetime "created_at", null: false
    t.text "final_text"
    t.bigint "message_id", null: false
    t.text "original_draft"
    t.integer "status", default: 0, null: false
    t.text "suggested_update"
    t.integer "suggestion_type", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["business_id"], name: "index_kb_suggestions_on_business_id"
    t.index ["message_id"], name: "index_kb_suggestions_on_message_id"
  end

  create_table "media_items", force: :cascade do |t|
    t.jsonb "ai_analysis", default: {}
    t.datetime "analyzed_at"
    t.bigint "business_id", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.integer "media_type", default: 0, null: false
    t.jsonb "platform_post_counts", default: {}
    t.integer "source", default: 0, null: false
    t.integer "times_posted", default: 0, null: false
    t.integer "times_selected", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["business_id", "checksum"], name: "index_media_items_on_business_id_and_checksum", unique: true
    t.index ["business_id", "times_posted", "times_selected", "created_at"], name: "idx_media_items_on_business_usage", order: { created_at: :desc }
    t.index ["business_id"], name: "index_media_items_on_business_id"
  end

  create_table "messages", force: :cascade do |t|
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
    t.datetime "created_at", null: false
    t.integer "direction", default: 0
    t.boolean "draft_edited", default: false
    t.text "draft_feedback"
    t.datetime "notified_at"
    t.text "original_ai_draft"
    t.text "owner_raw_input"
    t.text "owner_response"
    t.string "parent_platform_id"
    t.string "platform_message_id"
    t.integer "reply_version", default: 1, null: false
    t.integer "status", default: 0
    t.datetime "updated_at", null: false
    t.index ["conversation_id", "created_at"], name: "index_messages_on_conversation_id_and_created_at"
    t.index ["conversation_id"], name: "index_messages_on_conversation_id"
  end

  create_table "mobile_oauth_exchanges", force: :cascade do |t|
    t.string "code_digest", null: false
    t.datetime "consumed_at"
    t.datetime "created_at", null: false
    t.string "device_name"
    t.datetime "expires_at", null: false
    t.string "provider", null: false
    t.string "redirect_uri", null: false
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.bigint "user_id", null: false
    t.index ["code_digest"], name: "index_mobile_oauth_exchanges_on_code_digest", unique: true
    t.index ["expires_at"], name: "index_mobile_oauth_exchanges_on_expires_at"
    t.index ["user_id", "consumed_at"], name: "index_mobile_oauth_exchanges_on_user_id_and_consumed_at"
    t.index ["user_id"], name: "index_mobile_oauth_exchanges_on_user_id"
  end

  create_table "mobile_sessions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "device_name"
    t.datetime "last_used_at"
    t.datetime "revoked_at"
    t.string "token_digest", null: false
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.bigint "user_id", null: false
    t.index ["token_digest"], name: "index_mobile_sessions_on_token_digest", unique: true
    t.index ["user_id", "revoked_at"], name: "index_mobile_sessions_on_user_id_and_revoked_at"
    t.index ["user_id"], name: "index_mobile_sessions_on_user_id"
  end

  create_table "music_tracks", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.jsonb "ai_analysis", default: {}
    t.datetime "analyzed_at"
    t.datetime "created_at", null: false
    t.float "duration_seconds"
    t.jsonb "mood_tags", default: []
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["active"], name: "index_music_tracks_on_active"
    t.index ["mood_tags"], name: "index_music_tracks_on_mood_tags", using: :gin
  end

  create_table "outbound_deliveries", force: :cascade do |t|
    t.integer "attempts", default: 0, null: false
    t.text "body", null: false
    t.jsonb "booking_ids", default: [], null: false
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "delivered_at"
    t.string "error_type"
    t.bigint "message_id", null: false
    t.datetime "next_attempt_at", null: false
    t.boolean "notify_owner", default: true, null: false
    t.string "purpose", default: "customer_reply", null: false
    t.string "remote_reference"
    t.string "status", default: "pending", null: false
    t.datetime "updated_at", null: false
    t.integer "version", default: 1, null: false
    t.index ["message_id", "purpose", "version"], name: "idx_on_message_id_purpose_version_0856f29c6f", unique: true
    t.index ["status", "next_attempt_at"], name: "index_outbound_deliveries_on_status_and_next_attempt_at"
    t.check_constraint "status::text = ANY (ARRAY['pending'::character varying::text, 'sending'::character varying::text, 'sent'::character varying::text, 'failed'::character varying::text, 'unknown'::character varying::text])", name: "booking_confirmation_status"
  end

  create_table "platform_connections", force: :cascade do |t|
    t.bigint "business_id", null: false
    t.string "connection_type", default: "manual", null: false
    t.datetime "created_at", null: false
    t.text "credentials_blob"
    t.boolean "default_posting_target", default: false, null: false
    t.datetime "last_polled_at"
    t.boolean "monitored", default: false, null: false
    t.string "platform", null: false
    t.string "platform_asset_id", null: false
    t.boolean "publishing_enabled", default: false
    t.string "status", default: "active", null: false
    t.datetime "updated_at", null: false
    t.index ["business_id", "platform"], name: "index_platform_connections_on_business_id_and_platform"
    t.index ["business_id"], name: "index_platform_connections_on_business_id"
    t.index ["platform", "platform_asset_id"], name: "index_platform_connections_on_platform_and_platform_asset_id", unique: true
  end

  create_table "post_media_items", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "generated_post_id", null: false
    t.bigint "media_item_id", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["generated_post_id", "media_item_id"], name: "index_post_media_items_on_generated_post_id_and_media_item_id", unique: true
    t.index ["generated_post_id"], name: "index_post_media_items_on_generated_post_id"
    t.index ["media_item_id", "generated_post_id"], name: "idx_post_media_items_on_media_item_and_post"
    t.index ["media_item_id"], name: "index_post_media_items_on_media_item_id"
  end

  create_table "solid_cable_messages", force: :cascade do |t|
    t.binary "channel", null: false
    t.bigint "channel_hash", null: false
    t.datetime "created_at", null: false
    t.binary "payload", null: false
    t.index ["channel"], name: "index_solid_cable_messages_on_channel"
    t.index ["channel_hash"], name: "index_solid_cable_messages_on_channel_hash"
    t.index ["created_at"], name: "index_solid_cable_messages_on_created_at"
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.string "concurrency_key", null: false
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error"
    t.bigint "job_id", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "active_job_id"
    t.text "arguments"
    t.string "class_name", null: false
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "finished_at"
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at"
    t.datetime "updated_at", null: false
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "queue_name", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "hostname"
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.text "metadata"
    t.string "name", null: false
    t.integer "pid", null: false
    t.bigint "supervisor_id"
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.datetime "run_at", null: false
    t.string "task_key", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.text "arguments"
    t.string "class_name"
    t.string "command", limit: 2048
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.integer "priority", default: 0
    t.string "queue_name"
    t.string "schedule", null: false
    t.boolean "static", default: true, null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "job_id", null: false
    t.integer "priority", default: 0, null: false
    t.string "queue_name", null: false
    t.datetime "scheduled_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "expires_at", null: false
    t.string "key", null: false
    t.datetime "updated_at", null: false
    t.integer "value", default: 1, null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.boolean "admin", default: false, null: false
    t.string "avatar_url"
    t.string "confirmation_token"
    t.datetime "confirmed_at"
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.string "locale", default: "en", null: false
    t.string "name"
    t.string "password_digest"
    t.string "provider", null: false
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.string "uid", null: false
    t.string "unconfirmed_email"
    t.datetime "updated_at", null: false
    t.index ["confirmation_token"], name: "index_users_on_confirmation_token", unique: true
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["provider", "uid"], name: "index_users_on_provider_and_uid", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "ai_usage_logs", "businesses"
  add_foreign_key "assistant_messages", "businesses"
  add_foreign_key "billing_usage_events", "businesses"
  add_foreign_key "bookable_resources", "businesses"
  add_foreign_key "bookings", "bookable_resources"
  add_foreign_key "bookings", "businesses"
  add_foreign_key "bookings", "conversations"
  add_foreign_key "businesses", "users"
  add_foreign_key "content_adaptations", "cross_posts"
  add_foreign_key "conversations", "businesses"
  add_foreign_key "cross_posts", "businesses"
  add_foreign_key "generated_posts", "businesses"
  add_foreign_key "generated_posts", "music_tracks"
  add_foreign_key "kb_suggestions", "businesses"
  add_foreign_key "kb_suggestions", "messages"
  add_foreign_key "media_items", "businesses"
  add_foreign_key "messages", "conversations"
  add_foreign_key "mobile_oauth_exchanges", "users"
  add_foreign_key "mobile_sessions", "users"
  add_foreign_key "outbound_deliveries", "messages"
  add_foreign_key "platform_connections", "businesses"
  add_foreign_key "post_media_items", "generated_posts"
  add_foreign_key "post_media_items", "media_items"
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
end
