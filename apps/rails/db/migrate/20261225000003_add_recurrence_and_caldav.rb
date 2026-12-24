class AddRecurrenceAndCaldav < ActiveRecord::Migration[8.1]
  def change
    change_table :todos do |t|
      t.string :recurrence
      # The due value that occurrences are counted from, without its zone.
      t.string :recurrence_anchor

      t.string :uid
      t.string :resource_name
      # What a CalDAV client last sent, kept up to date with changes made elsewhere. Null
      # until a client writes the to-do.
      t.text :ical
    end
    reversible do |direction|
      direction.up { execute "UPDATE todos SET uid = id, resource_name = id || '.ics'" }
    end
    change_column_null :todos, :uid, false
    change_column_null :todos, :resource_name, false
    add_index :todos, [ :list_id, :uid ], unique: true, where: "deleted_at IS NULL"
    add_index :todos, [ :list_id, :resource_name ], unique: true, where: "deleted_at IS NULL"

    create_table :app_passwords, id: :uuid, default: nil do |t|
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :digest, null: false, index: { unique: true }
      t.timestamps precision: 3
    end
  end
end
