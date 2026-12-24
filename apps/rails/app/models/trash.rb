# Deleted lists and to-dos that can still be restored, most recently deleted first.
class Trash
  ORDER = Keyset.new("trash", "deleted_at", type: "timestamp", descending: true)

  def initialize(user) = @user = user

  # A deleted list stands for everything in it, so its to-dos aren't shown separately.
  def page(cursor:, limit:)
    ORDER.pages([ @user.lists.in_trash, @user.todos.in_trash ], cursor:, limit:)
  end
end
