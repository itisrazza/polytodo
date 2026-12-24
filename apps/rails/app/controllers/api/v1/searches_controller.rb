class Api::V1::SearchesController < Api::V1::BaseController
  def show
    search = Search.new(current_user, params[:q])
    return invalid_field(:q) unless search.valid?
    render_page(search.page(**paging)) { |todo| todo_json(todo) }
  end
end
