class TodosController < ApplicationController
  before_action(only: :edit) { @todo = current_user.todo!(params[:id]) }
  before_action(only: %i[update destroy]) { @todo = current_user.todo!(params[:id], :edit) }

  def create
    list = current_user.list!(params[:list_id], :edit)
    todo = list.todos.build(params.expect(todo: %i[title]))
    if todo.save
      redirect_to list, status: :see_other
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
    @todo.assign_attributes(params.expect(todo: %i[title description status priority assignee_id recurrence version]))
    return true unless params[:due]

    @due_date, @due_time, @due_zone = params.expect(due: %i[date time zone]).values_at(:date, :time, :zone)
    @todo.due = parse_due
    true
  rescue Due::Invalid
    @todo.validate
    @todo.errors.add(:base, "Due date isn't valid")
    false
  end

  def parse_due
    if @due_date.blank?
      raise Due::Invalid if @due_time.present?
    elsif @due_time.blank?
      Due.new(date: @due_date)
    else
      time = @due_time.length == 5 ? "#{@due_time}:00" : @due_time
      Due.new(local: "#{@due_date}T#{time}", time_zone: @due_zone)
    end
  end

  def remember_due_fields(due)
    @due_date = due&.date&.iso8601 || due&.local&.strftime("%Y-%m-%d")
    @due_time = due&.local&.strftime(due.local.sec.zero? ? "%H:%M" : "%H:%M:%S")
    @due_zone = due&.time_zone || current_user.time_zone
  end
end
