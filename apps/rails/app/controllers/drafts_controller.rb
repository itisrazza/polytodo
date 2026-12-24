# Quick add: fills in the form for a new to-do from a description. Only sending that form
# saves anything.
class DraftsController < ApplicationController
  include DueFields

  before_action { raise ActiveRecord::RecordNotFound unless Ai.available_to?(current_user) }

  def create
    list = current_user.list!(params[:list_id], :edit)
    text = params.expect(draft: [ :text ])[:text].strip.first(Draft::LONGEST)
    return redirect_to list, status: :see_other if text.empty?

    begin
      @todo = Draft.new(list, current_user, text).todo
    rescue Ai::Failed
      @todo = list.todos.build(title: text.first(500))
      flash.now[:alert] = "That couldn't be drafted, so the rest is up to you."
    end
    remember_due_fields(@todo.due)
    render "todos/new"
  end
end
