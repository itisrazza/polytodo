# Finds to-dos holding all the given words, in their titles or descriptions. The words are
# in a generated column, "words", so they can't fall out of step.
class Search
  # Punctuation goes first: left alone, Postgres reads "either/or" as one word, a file path.
  # The migration that added the column has its own copy, because changing this means
  # building the column again. The collation makes it work the same in any database.
  def self.words_sql(text)
    %(regexp_replace(lower(#{text} COLLATE "und-x-icu"), '[^[:alnum:]]+', ' ', 'g'))
  end

  NEWEST_FIRST = Keyset.new("search", "todos.created_at", type: "timestamp", descending: true)
  LONGEST = 500

  def initialize(user, query)
    @user = user
    @query = query
  end

  def valid? = @query.is_a?(String) && @query.valid_encoding? && @query.length.between?(1, LONGEST) && @query.exclude?("\0")

  def page(**) = NEWEST_FIRST.page(todos.preload(:assignee, :list), **)

  private

  def todos
    Todo.live.where(list_id: @user.lists.live.select(:id))
        .where("todos.words @@ plainto_tsquery('simple', #{self.class.words_sql("?")})", @query)
  end
end
