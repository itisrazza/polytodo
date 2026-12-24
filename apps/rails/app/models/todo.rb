class Todo < ApplicationRecord
  include SoftDeletable

  self.locking_column = :version

  belongs_to :list

  enum :status, { open: "open", in_progress: "in_progress", done: "done", cancelled: "cancelled" },
       prefix: true, validate: true
  enum :priority, { none: 0, low: 1, medium: 2, high: 3 }, prefix: true, validate: true

  validates :title, presence: true, length: { maximum: 500 }
  validates :description, length: { maximum: 20_000 }

  before_save :set_completed_at, if: :will_save_change_to_status?

  def due
    if due_on
      Due.new(date: due_on.iso8601)
    elsif due_local
      Due.new(local: due_local.strftime("%Y-%m-%dT%H:%M:%S"), time_zone: due_zone)
    end
  end

  def due=(due)
    self.due_on = due&.date
    self.due_local = due&.local
    self.due_zone = due&.time_zone
    self.due_at = due&.sort_at
  end

  def finished? = status_done? || status_cancelled?
  def overdue_for?(user) = !finished? && !!due&.overdue?(user)

  private

  def set_completed_at
    self.completed_at = status_done? ? Time.current : nil
  end
end
