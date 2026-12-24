class List < ApplicationRecord
  include SoftDeletable
  include Tracked

  self.locking_column = :version

  DEFAULT_COLOUR = "#3b82f6"
  ROLES_THAT_CAN = { read: %w[owner editor viewer], edit: %w[owner editor], manage: %w[owner] }.freeze

  has_many :memberships
  has_many :members, through: :memberships, source: :user
  has_many :todos
  has_many :invitations
  has_many :activities

  attribute :colour, default: DEFAULT_COLOUR
  normalizes :colour, with: ->(colour) { colour.downcase }

  validates :name, presence: true, length: { maximum: 200 }
  validates :colour, presence: true
  validates :colour, format: /\A#\h{6}\z/, allow_blank: true

  def self.create_for!(user, attributes)
    new(attributes).tap do |list|
      list.memberships.build(user:, role: :owner)
      list.save!
    end
  end

  # Takes the next number for a change. The row stays locked until the transaction ends,
  # so a number never becomes visible before a lower one. That's what CalDAV sync and
  # event replay rely on, and it means changes to one list happen one at a time.
  def self.next_change!(id)
    connection.select_value(sanitize_sql([ "UPDATE lists SET change_seq = change_seq + 1 WHERE id = ? RETURNING change_seq", id ]))
  end

  def role_of(user) = memberships.find { |membership| membership.user_id == user.id }&.role
  def allows?(user, ability) = ROLES_THAT_CAN.fetch(ability).include?(role_of(user))

  def authorize!(user, ability)
    raise Forbidden unless allows?(user, ability)
    self
  end

  # Logs a change to something in the list that isn't a to-do, such as its members.
  def log!(action, subject_id, fields: [])
    Activity.record!(list_id: id, seq: List.next_change!(id), action:, subject_id:, fields:)
  end

  private

  def tracked_list_id = id
  # A new list has no row to take a number from until it's saved.
  def number_change = @change_number = (List.next_change!(id) unless new_record?)
end
