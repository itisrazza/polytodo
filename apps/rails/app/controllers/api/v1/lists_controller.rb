class Api::V1::ListsController < Api::V1::BaseController
  ORDER = Keyset.new("lists", "lists.created_at", type: "timestamp")

  def index
    render_page(ORDER.page(current_user.lists.live.preload(:memberships), **paging)) { |list| list_json(list) }
  end

  def show = render_list(find_list)

  def create
    fields = input(**field_types)
    idempotently { render_list List.create_for!(current_user, fields), status: :created }
  end

  def update
    list = find_list
    check_version list
    list.update!(input(**field_types))
    render_list list
  end

  def destroy
    list = find_list
    check_version list
    list.soft_delete!
    head :no_content
  end

  def restore
    list = current_user.lists.retained.find(params[:id])
    list.restore!
    render_list list
  end

  private

  def field_types = { name: :string, colour: :string }
  def find_list = current_user.lists.live.find(params[:id])
  def render_list(list, **) = render_versioned(list, list_json(list), **)
end
