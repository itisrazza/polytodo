class User < ApplicationRecord
  has_secure_password

  has_many :sessions
  has_many :api_tokens
  has_many :app_passwords
  has_many :passkeys
  has_many :identities
  has_many :memberships
  has_many :lists, through: :memberships

  normalizes :email, with: ->(email) { email.strip.downcase }

  validates :email, presence: true
  validates :email, format: URI::MailTo::EMAIL_REGEXP, length: { maximum: 254 },
                    uniqueness: true, allow_blank: true
  validates :name, presence: true, length: { maximum: 200 }
  # has_secure_password also refuses passwords over 72 bytes, which bcrypt would cut short.
  validates :password, length: { minimum: 12 }, allow_blank: true
  validate :time_zone_is_known

  def today = Time.current.in_time_zone(time_zone).to_date

  # Uniqueness validation can't see a sign-up that is still in progress.
  def save(**)
    super
  rescue ActiveRecord::RecordNotUnique
    errors.add(:email, :taken)
    false
  end

  # Finds a list or to-do that hasn't been deleted, and checks what the user may do with it.
  def list!(id, ability = :read) = lists.live.find(id).authorize!(self, ability)

  def todo!(id, ability = :read)
    Todo.live.where(list_id: lists.live.select(:id)).find(id).tap { |todo| todo.list.authorize!(self, ability) }
  end

  def attachment!(id, ability = :read)
    Attachment.with_attached_file.find(id).tap { |attachment| todo!(attachment.todo_id, ability) }
  end

  def restorable_list!(id) = lists.retained.find(id).authorize!(self, :manage)

  def restorable_todo!(id)
    Todo.retained.where(list_id: lists.live.select(:id)).find(id).tap { |todo| todo.list.authorize!(self, :edit) }
  end

  # The lists where the user's role allows something.
  def lists_that_allow(ability) = lists.where(memberships: { role: List::ROLES_THAT_CAN.fetch(ability) })

  private

  def time_zone_is_known
    errors.add(:time_zone, :invalid) unless Due.zone?(time_zone)
  end
end
