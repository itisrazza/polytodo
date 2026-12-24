class TodosController < ApplicationController
  include DueFields

  before_action(only: :edit) { @todo = current_user.todo!(params[:id]) }
  before_action(only: %i[update destroy]) { @todo = current_user.todo!(params[:id], :edit) }

  def create
    list = current_user.list!(params[:list_id], :edit)
    @todo = todo = list.todos.build
    if assign_todo && todo.save
      redirect_to list, status: :see_other
    elsif params[:due]
      render :new, status: :unprocessable_content
    else
      redirect_to list, alert: "Title #{todo.errors[:title].first}.", status: :see_other
    end
  end

  def edit
    return render :show unless @todo.list.allows?(current_user, :edit)
    remember_due_fields(@todo.due)
  end

  def update
    if assign_todo && @todo.save
      redirect_to @todo.list, status: :see_other
    else
      render :edit, status: :unprocessable_content
    end
  rescue ActiveRecord::StaleObjectError
    @current = Todo.find(@todo.id)
    remember_due_fields(@todo.due) unless params[:due]
    render :edit, status: :conflict
  end

  def destroy
    @todo.soft_delete!
    redirect_to @todo.list, status: :see_other, notice: "Deleted “#{@todo.title}”.",
                            flash: { undo: restore_todo_path(@todo) }
  end

  def restore
    todo = current_user.restorable_todo!(params[:id])
    todo.restore!
    redirect_to todo.list, notice: "Restored “#{todo.title}”.", status: :see_other
  rescue Todo::UidInUse
    redirect_to trash_path, alert: "A calendar app has since added this to-do again.", status: :see_other
  end

  private

  # The due fields are only sent by the full form, not by the Complete button.
  def assign_todo
    @todo.assign_attributes(params.expect(todo: %i[title description status priority assignee_id recurrence estimate_minutes version]))
    return true unless params[:due]

    @todo.due = due_from_fields
    true
  rescue Due::Invalid
    @todo.validate
    @todo.errors.add(:base, "Due date isn't valid")
    false
  end
end
