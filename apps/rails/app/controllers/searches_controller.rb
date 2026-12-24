class SearchesController < ApplicationController
  def show
    @query = params[:q].to_s
    search = Search.new(current_user, @query)
    @todos, @next_cursor = search.page(cursor: params[:cursor].presence, limit: 50) if search.valid?
  rescue Keyset::InvalidCursor
    redirect_to search_path(q: @query)
  end
end
