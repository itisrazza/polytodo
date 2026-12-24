class User < ApplicationRecord
  has_secure_password

  has_many :sessions
  has_many :api_tokens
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

  # Reads and changes to-dos in lists that haven't been deleted.
  def todos = Todo.where(list_id: lists.live.select(:id))

  private

  def time_zone_is_known
    errors.add(:time_zone, :invalid) unless Due.zone?(time_zone)
  end
end
