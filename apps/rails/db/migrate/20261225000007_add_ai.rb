class AddAi < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :ai_enabled, :boolean, null: false, default: false

    # How many requests each user has made to the AI provider on a day.
    create_table :ai_usages, primary_key: [ :user_id, :date ] do |t|
      t.references :user, type: :uuid, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.date :date, null: false
      t.integer :requests, null: false
      t.datetime :created_at, precision: 3, null: false, index: true
    end
  end
end
