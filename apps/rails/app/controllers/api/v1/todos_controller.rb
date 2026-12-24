class Api::V1::TodosController < Api::V1::BaseController
  def index
    query = TodoQuery.new(find_list.todos.live, params)
    render_page(query.page(**paging)) { |todo| todo_json(todo) }
  end

  def show = render_todo(find_todo)

  def create
    list = find_list
    fields = input(**field_types)
    idempotently { render_todo list.todos.create!(fields), status: :created }
  end

  def update
    todo = find_todo
    check_version todo
    todo.update!(input(**field_types))
    render_todo todo
  end

  def destroy
    todo = find_todo
    check_version todo
    todo.soft_delete!
    head :no_content
  end

  def restore
    todo = current_user.todos.retained.find(params[:id])
    todo.restore!
    render_todo todo
  end

  private

  def field_types
    { title: :string, description: :clearable_string, status: :string, priority: :string, due: :due }
  end

  def find_list = current_user.lists.live.find(params[:list_id])
  def find_todo = current_user.todos.live.find(params[:id])
  def render_todo(todo, **) = render_versioned(todo, todo_json(todo), **)
end
