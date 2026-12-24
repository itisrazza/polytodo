class TrashController < ApplicationController
  def show
    @items, @next_cursor = Trash.new(current_user).page(cursor: params[:cursor].presence, limit: 50)
  rescue Keyset::InvalidCursor
    redirect_to trash_path
  end
end
