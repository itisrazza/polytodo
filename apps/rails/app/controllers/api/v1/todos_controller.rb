class Api::V1::TodosController < Api::V1::BaseController
  def index
    query = TodoQuery.new(current_user.list!(params[:list_id]).todos.live, params)
    render_page(query.page(**paging)) { |todo| todo_json(todo) }
  end

  def show = render_todo(current_user.todo!(params[:id]))

  def create
    list = current_user.list!(params[:list_id], :edit)
    fields = input(**field_types)
    idempotently { render_todo list.todos.create!(fields), status: :created }
  end

  def update
    todo = current_user.todo!(params[:id], :edit)
    check_version todo
    todo.update!(input(**field_types))
    render_todo todo
  end

  def destroy
    todo = current_user.todo!(params[:id], :edit)
    check_version todo
    todo.soft_delete!
    head :no_content
  end

  def restore
    todo = current_user.restorable_todo!(params[:id])
    todo.restore!
    render_todo todo
  end

  private

  def field_types
    { title: :string, description: :clearable_string, status: :string, priority: :string, due: :due,
      assignee_id: :id, recurrence: :nullable_string, estimate_minutes: :integer }
  end

  def render_todo(todo, **) = render_versioned(todo, todo_json(todo), **)
end
