class AddBackgroundWork < ActiveRecord::Migration[8.1]
  def change
    create_table :recommendations, id: :uuid, default: nil do |t|
      t.references :user, type: :uuid, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.date :date, null: false
      # [{ "todo_id", "score", "reasons" }], best first.
      t.jsonb :items, null: false
      t.datetime :created_at, precision: 3, null: false
      t.index [ :user_id, :date ], unique: true
    end

    create_table :reminders, id: :uuid, default: nil do |t|
      t.references :todo, type: :uuid, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :due, null: false
      t.datetime :created_at, precision: 3, null: false
      t.index [ :todo_id, :user_id, :due ], unique: true
    end

    change_table :todos do |t|
      t.index :due_at, where: "deleted_at IS NULL AND assignee_id IS NOT NULL AND status IN ('open', 'in_progress')",
                       name: "index_todos_on_due_at_for_reminders"
      t.index :deleted_at, where: "deleted_at IS NOT NULL"
    end
    add_index :lists, :deleted_at, where: "deleted_at IS NOT NULL"
    %i[sessions invitations idempotency_keys sign_in_attempts recommendations].each { |table| add_index table, :created_at }
  end
end
