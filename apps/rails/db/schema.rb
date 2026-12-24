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

ActiveRecord::Schema[8.1].define(version: 2026_12_25_000008) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.uuid "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "activities", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "list_id", null: false
    t.bigint "seq", null: false
    t.uuid "actor_id", null: false
    t.string "source", null: false
    t.string "action", null: false
    t.uuid "subject_id", null: false
    t.integer "version"
    t.string "fields", default: [], null: false, array: true
    t.datetime "created_at", precision: 3, null: false
    t.index ["list_id", "seq"], name: "index_activities_on_list_id_and_seq", unique: true
    t.index ["subject_id"], name: "index_activities_on_subject_id"
  end

  create_table "ai_usages", primary_key: ["user_id", "date"], force: :cascade do |t|
    t.uuid "user_id", null: false
    t.date "date", null: false
    t.integer "requests", null: false
    t.datetime "created_at", precision: 3, null: false
    t.index ["created_at"], name: "index_ai_usages_on_created_at"
  end

  create_table "api_tokens", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "name", null: false
    t.string "access", null: false
    t.string "digest", null: false
    t.datetime "created_at", precision: 3, null: false
    t.datetime "updated_at", precision: 3, null: false
    t.index ["digest"], name: "index_api_tokens_on_digest", unique: true
    t.index ["user_id"], name: "index_api_tokens_on_user_id"
  end

  create_table "app_passwords", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "name", null: false
    t.string "digest", null: false
    t.datetime "created_at", precision: 3, null: false
    t.datetime "updated_at", precision: 3, null: false
    t.index ["digest"], name: "index_app_passwords_on_digest", unique: true
    t.index ["user_id"], name: "index_app_passwords_on_user_id"
  end

  create_table "attachments", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "todo_id", null: false
    t.datetime "created_at", precision: 3, null: false
    t.index ["todo_id"], name: "index_attachments_on_todo_id"
  end

  create_table "idempotency_keys", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "key", null: false
    t.string "fingerprint", null: false
    t.integer "status"
    t.string "etag"
    t.text "body"
    t.datetime "created_at", precision: 3, null: false
    t.index ["created_at"], name: "index_idempotency_keys_on_created_at"
    t.index ["user_id", "key"], name: "index_idempotency_keys_on_user_id_and_key", unique: true
  end

  create_table "identities", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "issuer", null: false
    t.string "subject", null: false
    t.string "email"
    t.datetime "created_at", precision: 3, null: false
    t.index ["issuer", "subject"], name: "index_identities_on_issuer_and_subject", unique: true
    t.index ["user_id"], name: "index_identities_on_user_id"
  end

  create_table "invitations", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "list_id", null: false
    t.string "email", null: false
    t.string "role", null: false
    t.string "digest", null: false
    t.datetime "accepted_at", precision: 3
    t.datetime "created_at", precision: 3, null: false
    t.datetime "updated_at", precision: 3, null: false
    t.index ["created_at"], name: "index_invitations_on_created_at"
    t.index ["digest"], name: "index_invitations_on_digest", unique: true
    t.index ["list_id"], name: "index_invitations_on_list_id"
  end

  create_table "lists", id: :uuid, default: nil, force: :cascade do |t|
    t.string "name", null: false
    t.string "colour", null: false
    t.integer "version", default: 0, null: false
    t.datetime "deleted_at", precision: 3
    t.datetime "created_at", precision: 3, null: false
    t.datetime "updated_at", precision: 3, null: false
    t.bigint "change_seq", default: 0, null: false
    t.bigint "purged_through", default: 0, null: false
    t.index ["deleted_at"], name: "index_lists_on_deleted_at", where: "(deleted_at IS NOT NULL)"
  end

  create_table "memberships", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "list_id", null: false
    t.uuid "user_id", null: false
    t.string "role", null: false
    t.datetime "created_at", precision: 3, null: false
    t.datetime "updated_at", precision: 3, null: false
    t.index ["list_id", "user_id"], name: "index_memberships_on_list_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_memberships_on_user_id"
  end

  create_table "passkeys", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "name", null: false
    t.string "external_id", null: false
    t.string "public_key", null: false
    t.bigint "sign_count", null: false
    t.datetime "last_used_at", precision: 3
    t.datetime "created_at", precision: 3, null: false
    t.datetime "updated_at", precision: 3, null: false
    t.index ["external_id"], name: "index_passkeys_on_external_id", unique: true
    t.index ["user_id"], name: "index_passkeys_on_user_id"
  end

  create_table "recommendations", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.date "date", null: false
    t.jsonb "items", null: false
    t.datetime "created_at", precision: 3, null: false
    t.index ["created_at"], name: "index_recommendations_on_created_at"
    t.index ["user_id", "date"], name: "index_recommendations_on_user_id_and_date", unique: true
  end

  create_table "reminders", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "todo_id", null: false
    t.uuid "user_id", null: false
    t.string "due", null: false
    t.datetime "created_at", precision: 3, null: false
    t.index ["todo_id", "user_id", "due"], name: "index_reminders_on_todo_id_and_user_id_and_due", unique: true
    t.index ["user_id"], name: "index_reminders_on_user_id"
  end

  create_table "sessions", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.datetime "created_at", precision: 3, null: false
    t.datetime "updated_at", precision: 3, null: false
    t.index ["created_at"], name: "index_sessions_on_created_at"
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "sign_in_attempts", id: :uuid, default: nil, force: :cascade do |t|
    t.string "email_digest", null: false
    t.datetime "created_at", precision: 3, null: false
    t.index ["created_at"], name: "index_sign_in_attempts_on_created_at"
    t.index ["email_digest", "created_at"], name: "index_sign_in_attempts_on_email_digest_and_created_at"
  end

  create_table "solid_queue_batch_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "batch_id", null: false
    t.datetime "created_at", null: false
    t.index ["batch_id"], name: "index_solid_queue_batch_executions_on_batch_id"
    t.index ["job_id"], name: "index_solid_queue_batch_executions_on_job_id", unique: true
  end

  create_table "solid_queue_batches", force: :cascade do |t|
    t.string "active_job_batch_id"
    t.string "description"
    t.text "on_finish"
    t.text "on_success"
    t.text "on_failure"
    t.text "metadata"
    t.integer "total_jobs", default: 0, null: false
    t.integer "completed_jobs", default: 0, null: false
    t.integer "failed_jobs", default: 0, null: false
    t.datetime "enqueued_at"
    t.datetime "finished_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["active_job_batch_id"], name: "index_solid_queue_batches_on_active_job_batch_id", unique: true
    t.index ["finished_at"], name: "index_solid_queue_batches_on_finished_at"
  end

  create_table "solid_queue_blocked_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.string "concurrency_key", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.index ["concurrency_key", "priority", "job_id"], name: "index_solid_queue_blocked_executions_for_release"
    t.index ["expires_at", "concurrency_key"], name: "index_solid_queue_blocked_executions_for_maintenance"
    t.index ["job_id"], name: "index_solid_queue_blocked_executions_on_job_id", unique: true
  end

  create_table "solid_queue_claimed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.bigint "process_id"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_claimed_executions_on_job_id", unique: true
    t.index ["process_id", "job_id"], name: "index_solid_queue_claimed_executions_on_process_id_and_job_id"
  end

  create_table "solid_queue_failed_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.text "error"
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_failed_executions_on_job_id", unique: true
  end

  create_table "solid_queue_jobs", force: :cascade do |t|
    t.string "queue_name", null: false
    t.string "class_name", null: false
    t.text "arguments"
    t.integer "priority", default: 0, null: false
    t.string "active_job_id"
    t.datetime "scheduled_at"
    t.datetime "finished_at"
    t.string "concurrency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "batch_id"
    t.index ["active_job_id"], name: "index_solid_queue_jobs_on_active_job_id"
    t.index ["batch_id"], name: "index_solid_queue_jobs_on_batch_id"
    t.index ["class_name"], name: "index_solid_queue_jobs_on_class_name"
    t.index ["finished_at"], name: "index_solid_queue_jobs_on_finished_at"
    t.index ["queue_name", "finished_at"], name: "index_solid_queue_jobs_for_filtering"
    t.index ["scheduled_at", "finished_at"], name: "index_solid_queue_jobs_for_alerting"
  end

  create_table "solid_queue_pauses", force: :cascade do |t|
    t.string "queue_name", null: false
    t.datetime "created_at", null: false
    t.index ["queue_name"], name: "index_solid_queue_pauses_on_queue_name", unique: true
  end

  create_table "solid_queue_processes", force: :cascade do |t|
    t.string "kind", null: false
    t.datetime "last_heartbeat_at", null: false
    t.bigint "supervisor_id"
    t.integer "pid", null: false
    t.string "hostname"
    t.text "metadata"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.index ["last_heartbeat_at"], name: "index_solid_queue_processes_on_last_heartbeat_at"
    t.index ["name", "supervisor_id"], name: "index_solid_queue_processes_on_name_and_supervisor_id", unique: true
    t.index ["supervisor_id"], name: "index_solid_queue_processes_on_supervisor_id"
  end

  create_table "solid_queue_ready_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_ready_executions_on_job_id", unique: true
    t.index ["priority", "job_id"], name: "index_solid_queue_poll_all"
    t.index ["queue_name", "priority", "job_id"], name: "index_solid_queue_poll_by_queue"
  end

  create_table "solid_queue_recurring_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "task_key", null: false
    t.datetime "run_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_recurring_executions_on_job_id", unique: true
    t.index ["task_key", "run_at"], name: "index_solid_queue_recurring_executions_on_task_key_and_run_at", unique: true
  end

  create_table "solid_queue_recurring_tasks", force: :cascade do |t|
    t.string "key", null: false
    t.string "schedule", null: false
    t.string "command", limit: 2048
    t.string "class_name"
    t.text "arguments"
    t.string "queue_name"
    t.integer "priority", default: 0
    t.boolean "static", default: true, null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_solid_queue_recurring_tasks_on_key", unique: true
    t.index ["static"], name: "index_solid_queue_recurring_tasks_on_static"
  end

  create_table "solid_queue_scheduled_executions", force: :cascade do |t|
    t.bigint "job_id", null: false
    t.string "queue_name", null: false
    t.integer "priority", default: 0, null: false
    t.datetime "scheduled_at", null: false
    t.datetime "created_at", null: false
    t.index ["job_id"], name: "index_solid_queue_scheduled_executions_on_job_id", unique: true
    t.index ["scheduled_at", "priority", "job_id"], name: "index_solid_queue_dispatch_all"
  end

  create_table "solid_queue_semaphores", force: :cascade do |t|
    t.string "key", null: false
    t.integer "value", default: 1, null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_solid_queue_semaphores_on_expires_at"
    t.index ["key", "value"], name: "index_solid_queue_semaphores_on_key_and_value"
    t.index ["key"], name: "index_solid_queue_semaphores_on_key", unique: true
  end

  create_table "todos", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "list_id", null: false
    t.string "title", null: false
    t.text "description", default: "", null: false
    t.string "status", default: "open", null: false
    t.integer "priority", default: 0, null: false
    t.date "due_on"
    t.datetime "due_local", precision: 0
    t.string "due_zone"
    t.datetime "due_at", precision: 0
    t.datetime "completed_at", precision: 3
    t.integer "version", default: 0, null: false
    t.datetime "deleted_at", precision: 3
    t.datetime "created_at", precision: 3, null: false
    t.datetime "updated_at", precision: 3, null: false
    t.bigint "change_seq", default: 0, null: false
    t.uuid "assignee_id"
    t.string "recurrence"
    t.string "recurrence_anchor"
    t.string "uid", null: false
    t.string "resource_name", null: false
    t.text "ical"
    t.virtual "words", type: :tsvector, as: "to_tsvector('simple'::regconfig, regexp_replace(lower(((((title)::text || ' '::text) || description) COLLATE \"und-x-icu\")), '[^[:alnum:]]+'::text, ' '::text, 'g'::text))", stored: true
    t.integer "estimate_minutes", default: 0, null: false
    t.index ["assignee_id"], name: "index_todos_on_assignee_id"
    t.index ["deleted_at"], name: "index_todos_on_deleted_at", where: "(deleted_at IS NOT NULL)"
    t.index ["due_at"], name: "index_todos_on_due_at_for_reminders", where: "((deleted_at IS NULL) AND (assignee_id IS NOT NULL) AND ((status)::text = ANY ((ARRAY['open'::character varying, 'in_progress'::character varying])::text[])))"
    t.index ["list_id", "change_seq"], name: "index_todos_on_list_id_and_change_seq"
    t.index ["list_id", "created_at", "id"], name: "index_todos_on_list_id_and_created_at_and_id"
    t.index ["list_id", "resource_name"], name: "index_todos_on_list_id_and_resource_name", unique: true, where: "(deleted_at IS NULL)"
    t.index ["list_id", "uid"], name: "index_todos_on_list_id_and_uid", unique: true, where: "(deleted_at IS NULL)"
    t.index ["words"], name: "index_todos_on_words", using: :gin
    t.check_constraint "(due_local IS NULL) = (due_zone IS NULL) AND (due_on IS NULL OR due_local IS NULL)", name: "todos_due_is_date_or_local_time"
  end

  create_table "users", id: :uuid, default: nil, force: :cascade do |t|
    t.string "email", null: false
    t.string "name", null: false
    t.string "password_digest", null: false
    t.string "time_zone", default: "UTC", null: false
    t.datetime "created_at", precision: 3, null: false
    t.datetime "updated_at", precision: 3, null: false
    t.boolean "ai_enabled", default: false, null: false
    t.index ["email"], name: "index_users_on_email", unique: true
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "activities", "lists", on_delete: :cascade
  add_foreign_key "activities", "users", column: "actor_id"
  add_foreign_key "ai_usages", "users", on_delete: :cascade
  add_foreign_key "api_tokens", "users", on_delete: :cascade
  add_foreign_key "app_passwords", "users", on_delete: :cascade
  add_foreign_key "attachments", "todos"
  add_foreign_key "idempotency_keys", "users", on_delete: :cascade
  add_foreign_key "identities", "users", on_delete: :cascade
  add_foreign_key "invitations", "lists", on_delete: :cascade
  add_foreign_key "memberships", "lists", on_delete: :cascade
  add_foreign_key "memberships", "users", on_delete: :cascade
  add_foreign_key "passkeys", "users", on_delete: :cascade
  add_foreign_key "recommendations", "users", on_delete: :cascade
  add_foreign_key "reminders", "todos", on_delete: :cascade
  add_foreign_key "reminders", "users", on_delete: :cascade
  add_foreign_key "sessions", "users", on_delete: :cascade
  add_foreign_key "solid_queue_batch_executions", "solid_queue_batches", column: "batch_id", on_delete: :cascade
  add_foreign_key "solid_queue_batch_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_blocked_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_claimed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_failed_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_ready_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_recurring_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "solid_queue_scheduled_executions", "solid_queue_jobs", column: "job_id", on_delete: :cascade
  add_foreign_key "todos", "lists", on_delete: :cascade
  add_foreign_key "todos", "memberships", column: ["list_id", "assignee_id"], primary_key: ["list_id", "user_id"], name: "todos_assignee_is_member"
end
