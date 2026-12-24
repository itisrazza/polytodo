# Deleted lists and to-dos that the user can still restore, most recently deleted first.
class Trash
  ORDER = Keyset.new("trash", "deleted_at", type: "timestamp", descending: true)

  def initialize(user) = @user = user

  # A deleted list stands for everything in it, so its to-dos aren't shown separately.
  def page(cursor:, limit:)
    lists = @user.lists_that_allow(:manage).in_trash
    todos = Todo.in_trash.where(list_id: @user.lists_that_allow(:edit).live.select(:id))
    ORDER.pages([ lists, todos ], cursor:, limit:)
  end
end
