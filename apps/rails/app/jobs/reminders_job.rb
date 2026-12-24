class RemindersJob < ApplicationJob
  def perform = Reminder.send_due
end
