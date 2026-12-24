class Api::V1::TrashController < Api::V1::BaseController
  def show
    render_page(Trash.new(current_user).page(**paging)) do |item|
      { type: item.model_name.element, id: item.id, list_id: item.is_a?(List) ? item.id : item.list_id,
        title: item.is_a?(List) ? item.name : item.title,
        deleted_at: timestamp(item.deleted_at), purge_at: timestamp(item.purge_at) }
    end
  end
end
