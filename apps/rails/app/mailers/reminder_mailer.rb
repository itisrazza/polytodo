class ReminderMailer < ApplicationMailer
  helper ApplicationHelper

  def due_soon
    reminder = params[:reminder]
    return unless reminder.current?

    @todo = reminder.todo
    @user = reminder.user
    @url = edit_todo_url(@todo)
    mail to: @user.email, subject: "Due soon: #{@todo.title.squish}"
  end
end
