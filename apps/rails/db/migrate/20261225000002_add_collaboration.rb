class AddCollaboration < ActiveRecord::Migration[8.1]
  def change
    # Numbers every change in a list. See List#next_change!.
    add_column :lists, :change_seq, :bigint, null: false, default: 0
    # The highest number given to anything that has since been purged.
    add_column :lists, :purged_through, :bigint, null: false, default: 0
    add_column :todos, :change_seq, :bigint, null: false, default: 0
    add_index :todos, [ :list_id, :change_seq ]

    # An assignee has to be a member of the same list, even when changes race.
    add_column :todos, :assignee_id, :uuid
    add_index :todos, :assignee_id
    add_foreign_key :todos, :memberships, column: [ :list_id, :assignee_id ], primary_key: [ :list_id, :user_id ],
                                          name: "todos_assignee_is_member"

    create_table :invitations, id: :uuid, default: nil do |t|
      t.references :list, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :email, null: false
      t.string :role, null: false
      t.string :digest, null: false, index: { unique: true }
      t.datetime :accepted_at, precision: 3
      t.timestamps precision: 3
    end

    create_table :activities, id: :uuid, default: nil do |t|
      t.references :list, type: :uuid, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.bigint :seq, null: false
      t.references :actor, type: :uuid, null: false, index: false, foreign_key: { to_table: :users }
      t.string :source, null: false
      t.string :action, null: false
      t.uuid :subject_id, null: false, index: true
      t.integer :version
      t.string :fields, array: true, null: false, default: []
      t.datetime :created_at, precision: 3, null: false
      t.index [ :list_id, :seq ], unique: true
    end
  end
end
