class ActivityController < ApplicationController
  def index
    @list = current_user.list!(params[:list_id])
    @activities, @next_cursor = Activity::NEWEST_FIRST.page(
      @list.activities.preload(:actor), cursor: params[:cursor].presence, limit: 50
    )
    ids = @activities.map(&:subject_id)
    @titles = { @list.id => @list.name }.merge(
      @list.todos.where(id: ids).pluck(:id, :title).to_h, User.where(id: ids).pluck(:id, :name).to_h
    )
  rescue Keyset::InvalidCursor
    redirect_to list_activity_index_path(params[:list_id])
  end
end
