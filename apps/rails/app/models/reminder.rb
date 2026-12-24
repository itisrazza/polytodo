# Records that someone has been reminded of a to-do. There is one for each value that its
# due date has had.
class Reminder < ApplicationRecord
  NOTICE = 24.hours
  BATCH = 500

  belongs_to :todo
  belongs_to :user

  # A date without a time is stored as the end of that day in UTC, up to 14 hours away from
  # the end of it where the assignee is.
  def self.send_due
    now = Time.current
    Todo.live.joins(:list).merge(List.live).where(status: %i[open in_progress]).where.not(assignee_id: nil)
        .where(due_at: (now - 14.hours)..(now + NOTICE + 14.hours))
        .select(:id, :assignee_id, :due_on, :due_local, :due_zone).preload(:assignee)
        .find_in_batches(batch_size: BATCH) do |todos|
      remind(todos.select { |todo| (now..now + NOTICE).cover?(todo.due.deadline_for(todo.assignee)) })
    end
  end

  # The record and the email's job are saved together, so there's never one without the other.
  def self.remind(todos)
    rows = todos.map do |todo|
      { id: SecureRandom.uuid_v7, todo_id: todo.id, user_id: todo.assignee_id, due: todo.due.key, created_at: Time.current }
    end
    return if rows.empty?

    transaction do
      added = insert_all(rows, unique_by: [ :todo_id, :user_id, :due ], returning: %w[id], record_timestamps: false)
      where(id: added.rows.flatten).each { |reminder| ReminderMailer.with(reminder:).due_soon.deliver_later }
    end
  end

  # The to-do may have changed between queueing the email and sending it.
  def current?
    !todo.deleted_at && !todo.list.deleted_at && !todo.finished? && todo.assignee_id == user_id && todo.due&.key == due
  end
end
