class Api::V1::ActivityController < Api::V1::BaseController
  def index
    list = current_user.list!(params[:list_id])
    render_page(Activity::NEWEST_FIRST.page(list.activities.preload(:actor), **paging)) { |activity| activity_json(activity) }
  end
end
