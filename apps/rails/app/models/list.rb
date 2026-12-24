class List < ApplicationRecord
  include SoftDeletable

  self.locking_column = :version

  DEFAULT_COLOUR = "#3b82f6"

  has_many :memberships
  has_many :todos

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

  def role_of(user) = memberships.find { |membership| membership.user_id == user.id }&.role
end
