class Todo < ApplicationRecord
  include SoftDeletable
  include Tracked

  self.locking_column = :version

  belongs_to :list
  has_many :attachments
  belongs_to :assignee, class_name: "User", optional: true

  enum :status, { open: "open", in_progress: "in_progress", done: "done", cancelled: "cancelled" },
       prefix: true, validate: true
  enum :priority, { none: 0, low: 1, medium: 2, high: 3 }, prefix: true, validate: true

  # A form sends an empty string for "Never".
  normalizes :recurrence, with: ->(rule) { rule.presence }

  validates :title, presence: true, length: { maximum: 500 }
  validates :description, length: { maximum: 20_000 }

  validates :estimate_minutes, numericality: { only_integer: true, in: 0..100_000 }

  validate :assignee_is_member, if: :will_save_change_to_assignee_id?

  validate :recurrence_is_supported, if: :will_save_change_to_recurrence?
  validate(if: -> { recurrence && !due && !from_caldav? }) { errors.add(:recurrence, :invalid) }

  before_validation(on: :create) { self.uid ||= id }
  before_validation(on: :create) { self.resource_name ||= "#{id}.ics" }
  before_save :set_recurrence_anchor
  before_save :advance, if: -> { will_save_change_to_status?(to: "done") && !from_caldav? }
  before_save :set_completed_at, if: :will_save_change_to_status?
  before_save :update_ical, if: -> { ical && persisted? && !from_caldav? }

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

  class UidInUse < StandardError; end

  # A CalDAV client may have since reused its name or its UID for another to-do.
  def restore!
    list.with_lock do
      reload
      next unless deleted_at
      raise UidInUse if list.todos.live.exists?(uid:)
      self.resource_name = "#{id}.ics" if list.todos.live.exists?(resource_name:)
      super
    end
  end

  # Nil if it doesn't repeat, or if a CalDAV client gave it a rule we can't work with.
  def rule = (Recurrence.parse(recurrence) if recurrence && due && Recurrence.supported?(recurrence))
  def anchor = Due.from_s(recurrence_anchor, due_zone)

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

  def from_caldav? = Current.source == "caldav"

  def recurrence_is_supported
    return if recurrence.nil? || from_caldav?
    errors.add(:recurrence, :invalid) if due && !Recurrence.parse(recurrence).suits?(due)
  rescue Recurrence::Invalid
    errors.add(:recurrence, :invalid)
  end

  def set_recurrence_anchor
    due_changed = %w[due_on due_local due_zone].intersect?(changes_to_save.keys)
    self.recurrence_anchor = (due.to_s if recurrence && due) if due_changed || will_save_change_to_recurrence?
  end

  # Completing a repeating to-do moves it on to its next occurrence, if there is one.
  # CalDAV clients do this themselves.
  def advance
    following = rule&.next_after(due, anchor:) { |occurrence| !occurrence.overdue?(Current.user) } or return
    self.due = following
    self.status = "open"
    @logged_action = "completed"
  end

  # Keeps what a client sent, changing only what was changed here.
  def update_ical
    fields = changes_to_save.keys.map { |column| Tracked::FIELD_NAMES.fetch(column, column) }.uniq
    return if (fields & %w[title description status priority due assignee_id recurrence]).empty?
    previous = User.find_by(id: assignee_id_in_database) if will_save_change_to_assignee_id?
    self.ical = Vtodo.parse(ical).write(self, fields, previous_assignee: previous).to_s
  end

  def tracked_list_id = list_id
  def number_change = self.change_seq = @change_number = List.next_change!(list_id)

  def assignee_is_member
    errors.add(:assignee_id, :invalid) if assignee_id_before_type_cast.present? && !list.memberships.exists?(user_id: assignee_id)
  end

  def set_completed_at
    self.completed_at = status_done? ? (completed_at if completed_at_changed?) || Time.current : nil
  end
end
