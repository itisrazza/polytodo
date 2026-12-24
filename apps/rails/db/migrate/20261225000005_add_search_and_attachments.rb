class AddSearchAndAttachments < ActiveRecord::Migration[8.1]
  def change
    words = %(regexp_replace(lower((title || ' ' || description) COLLATE "und-x-icu"), '[^[:alnum:]]+', ' ', 'g'))
    add_column :todos, :words, :virtual, type: :tsvector, as: "to_tsvector('simple', #{words})", stored: true
    add_index :todos, :words, using: :gin

    create_table :attachments, id: :uuid, default: nil do |t|
      # No cascade: a file has to be deleted from storage as well.
      t.references :todo, type: :uuid, null: false, foreign_key: true
      t.datetime :created_at, precision: 3, null: false
    end

    # Active Storage's own tables, except for the one for variants of images.
    create_table :active_storage_blobs do |t|
      t.string :key, null: false, index: { unique: true }
      t.string :filename, null: false
      t.string :content_type
      t.text :metadata
      t.string :service_name, null: false
      t.bigint :byte_size, null: false
      t.string :checksum
      t.datetime :created_at, null: false
    end
    create_table :active_storage_attachments do |t|
      t.string :name, null: false
      t.references :record, type: :uuid, null: false, polymorphic: true, index: false
      t.references :blob, null: false, foreign_key: { to_table: :active_storage_blobs }
      t.datetime :created_at, null: false
      t.index [ :record_type, :record_id, :name, :blob_id ], name: "index_active_storage_attachments_uniqueness", unique: true
    end
  end
end
