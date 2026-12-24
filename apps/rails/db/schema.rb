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

ActiveRecord::Schema[8.1].define(version: 2026_12_24_000001) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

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

  create_table "idempotency_keys", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.string "key", null: false
    t.string "fingerprint", null: false
    t.integer "status"
    t.string "etag"
    t.text "body"
    t.datetime "created_at", precision: 3, null: false
    t.index ["user_id", "key"], name: "index_idempotency_keys_on_user_id_and_key", unique: true
  end

  create_table "lists", id: :uuid, default: nil, force: :cascade do |t|
    t.string "name", null: false
    t.string "colour", null: false
    t.integer "version", default: 0, null: false
    t.datetime "deleted_at", precision: 3
    t.datetime "created_at", precision: 3, null: false
    t.datetime "updated_at", precision: 3, null: false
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

  create_table "sessions", id: :uuid, default: nil, force: :cascade do |t|
    t.uuid "user_id", null: false
    t.datetime "created_at", precision: 3, null: false
    t.datetime "updated_at", precision: 3, null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "sign_in_attempts", id: :uuid, default: nil, force: :cascade do |t|
    t.string "email_digest", null: false
    t.datetime "created_at", precision: 3, null: false
    t.index ["email_digest", "created_at"], name: "index_sign_in_attempts_on_email_digest_and_created_at"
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
    t.index ["list_id", "created_at", "id"], name: "index_todos_on_list_id_and_created_at_and_id"
    t.check_constraint "(due_local IS NULL) = (due_zone IS NULL) AND (due_on IS NULL OR due_local IS NULL)", name: "todos_due_is_date_or_local_time"
  end

  create_table "users", id: :uuid, default: nil, force: :cascade do |t|
    t.string "email", null: false
    t.string "name", null: false
    t.string "password_digest", null: false
    t.string "time_zone", default: "UTC", null: false
    t.datetime "created_at", precision: 3, null: false
    t.datetime "updated_at", precision: 3, null: false
    t.index ["email"], name: "index_users_on_email", unique: true
  end

  add_foreign_key "api_tokens", "users", on_delete: :cascade
  add_foreign_key "idempotency_keys", "users", on_delete: :cascade
  add_foreign_key "memberships", "lists", on_delete: :cascade
  add_foreign_key "memberships", "users", on_delete: :cascade
  add_foreign_key "sessions", "users", on_delete: :cascade
  add_foreign_key "todos", "lists", on_delete: :cascade
end
