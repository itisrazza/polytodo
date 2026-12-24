# The filters and sorts offered for the to-dos in a list, by both the API and the pages.
class TodoQuery
  class Invalid < StandardError
    attr_reader :field

    def initialize(field)
      @field = field
      super("Invalid #{field}")
    end
  end

  # To-dos without a due date come last in either direction.
  SORTS = [
    [ "created_at", "todos.created_at", "timestamp" ],
    [ "priority", "todos.priority", "integer" ],
    [ "due", "COALESCE(todos.due_at, 'infinity')", "timestamp", "COALESCE(todos.due_at, '-infinity')" ]
  ].flat_map do |name, expression, type, descending_expression|
    [ Keyset.new(name, expression, type:),
      Keyset.new("-#{name}", descending_expression || expression, type:, descending: true) ]
  end.index_by(&:name).freeze

  def initialize(scope, params)
    @scope = scope
    @params = params
  end

  def page(cursor:, limit:)
    keyset = SORTS[@params[:sort] || "created_at"] or raise Invalid, :sort
    keyset.page(filtered, cursor:, limit:)
  end

  private

  def filtered
    scope = @scope
    scope = scope.where(status: choice(:status, Todo.statuses)) if @params[:status]
    scope = scope.where(priority: choice(:priority, Todo.priorities)) if @params[:priority]
    scope = scope.where(assignee_id: assignee) if @params[:assignee_id]
    scope = scope.where(due_at: instant(:due_after)..) if @params[:due_after]
    scope = scope.where(due_at: ...instant(:due_before)) if @params[:due_before]
    scope
  end

  def choice(field, values)
    values.key?(@params[field]) ? @params[field] : raise(Invalid, field)
  end

  # "none" finds to-dos that aren't assigned to anyone.
  def assignee
    id = @params[:assignee_id]
    return if id == "none"
    id.to_s.match?(/\A\h{8}(-\h{4}){3}-\h{12}\z/) ? id : raise(Invalid, :assignee_id)
  end

  def instant(field)
    raise Invalid, field unless @params[field].is_a?(String)
    time = Time.iso8601(@params[field])
    time.year.between?(1, 9999) ? time : raise(Invalid, field)
  rescue ArgumentError
    raise Invalid, field
  end
end
