class AddPasskeysAndIdentities < ActiveRecord::Migration[8.1]
  def change
    create_table :passkeys, id: :uuid, default: nil do |t|
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.string :external_id, null: false, index: { unique: true }
      t.string :public_key, null: false
      t.bigint :sign_count, null: false
      t.datetime :last_used_at, precision: 3
      t.timestamps precision: 3
    end

    # Accounts at an OpenID Connect provider that can sign in as a user.
    create_table :identities, id: :uuid, default: nil do |t|
      t.references :user, type: :uuid, null: false, foreign_key: { on_delete: :cascade }
      t.string :issuer, null: false
      t.string :subject, null: false
      t.string :email
      t.datetime :created_at, precision: 3, null: false
      t.index [ :issuer, :subject ], unique: true
    end
  end
end
