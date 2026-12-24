class Todo < ApplicationRecord
  include SoftDeletable
  include Tracked

  self.locking_column = :version

  belongs_to :list
  belongs_to :assignee, class_name: "User", optional: true

  enum :status, { open: "open", in_progress: "in_progress", done: "done", cancelled: "cancelled" },
       prefix: true, validate: true
  enum :priority, { none: 0, low: 1, medium: 2, high: 3 }, prefix: true, validate: true

  validates :title, presence: true, length: { maximum: 500 }
  validates :description, length: { maximum: 20_000 }

  validate :assignee_is_member, if: :will_save_change_to_assignee_id?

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

  # Validation can't see a member who is being removed at the same moment, but the foreign
  # key can.
  def create_or_update(**)
    super
  rescue ActiveRecord::InvalidForeignKey => error
    raise unless error.message.include?("todos_assignee_is_member")
    errors.add(:assignee_id, :invalid)
    raise ActiveRecord::RecordInvalid, self
  end

  def tracked_list_id = list_id
  def number_change = self.change_seq = @change_number = List.next_change!(list_id)

  def assignee_is_member
    errors.add(:assignee_id, :invalid) if assignee_id_before_type_cast.present? && !list.memberships.exists?(user_id: assignee_id)
  end

  def set_completed_at
    self.completed_at = status_done? ? Time.current : nil
  end
end
