class BriefingsController < ApplicationController
  def show
    raise ActiveRecord::RecordNotFound unless Ai.available_to?(current_user)
    items = Recommendation.today(current_user).current_items
    request.env.fetch("rack.hijack").call
    Briefing.send_to(request.env.fetch("rack.hijack_io"), current_user, items) { |todo| edit_todo_path(todo) }
    head :ok # ignored by the server, now that the socket is ours
  end
end
