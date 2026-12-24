# Can run while the version before this one is still serving. Postgres adds a column with a
# constant default without rewriting the table, and the old version neither reads nor writes
# it. The table is locked only for a moment, but waiting for that lock would make everyone
# else wait too, so it gives up quickly instead, and can be run again.
class AddEstimates < ActiveRecord::Migration[8.1]
  def up
    execute "SET LOCAL lock_timeout = '2s'"
    add_column :todos, :estimate_minutes, :integer, null: false, default: 0
  end

  def down
    execute "SET LOCAL lock_timeout = '2s'"
    remove_column :todos, :estimate_minutes
  end
end
