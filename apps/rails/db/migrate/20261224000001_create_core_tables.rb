class CreateCoreTables < ActiveRecord::Migration[8.1]
  def change
    create_table :users, id: :uuid, default: nil do |t|
      t.string :email, null: false, index: { unique: true }
      t.string :name, null: false
      t.string :password_digest, null: false
      t.string :time_zone, null: false, default: "UTC"
      t.timestamps precision: 3
    end

    create_table :sessions, id: :uuid, default: nil do |t|
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps precision: 3
    end

    create_table :api_tokens, id: :uuid, default: nil do |t|
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :access, null: false
      t.string :digest, null: false, index: { unique: true }
      t.timestamps precision: 3
    end

    create_table :sign_in_attempts, id: :uuid, default: nil do |t|
      t.string :email_digest, null: false
      t.datetime :created_at, precision: 3, null: false
      t.index [ :email_digest, :created_at ]
    end

    create_table :idempotency_keys, id: :uuid, default: nil do |t|
      t.references :user, type: :uuid, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :key, null: false
      t.string :fingerprint, null: false
      t.integer :status
      t.string :etag
      t.text :body
      t.datetime :created_at, precision: 3, null: false
      t.index [ :user_id, :key ], unique: true
    end

    create_table :lists, id: :uuid, default: nil do |t|
      t.string :name, null: false
      t.string :colour, null: false
      t.integer :version, null: false, default: 0
      t.datetime :deleted_at, precision: 3
      t.timestamps precision: 3
    end

    create_table :memberships, id: :uuid, default: nil do |t|
      t.references :list, type: :uuid, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :role, null: false
      t.timestamps precision: 3
      t.index [ :list_id, :user_id ], unique: true
    end

    create_table :todos, id: :uuid, default: nil do |t|
      t.references :list, type: :uuid, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :title, null: false
      t.text :description, null: false, default: ""
      t.string :status, null: false, default: "open"
      t.integer :priority, null: false, default: 0
      # A due value is either due_on, or due_local with due_zone. due_at is derived from
      # them, and only used for sorting and filtering.
      t.date :due_on
      t.datetime :due_local, precision: 0
      t.string :due_zone
      t.datetime :due_at, precision: 0
      t.datetime :completed_at, precision: 3
      t.integer :version, null: false, default: 0
      t.datetime :deleted_at, precision: 3
      t.timestamps precision: 3
      t.index [ :list_id, :created_at, :id ]
      t.check_constraint "(due_local IS NULL) = (due_zone IS NULL) AND (due_on IS NULL OR due_local IS NULL)",
                         name: "todos_due_is_date_or_local_time"
    end
  end
end
