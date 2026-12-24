class Invitation < ApplicationRecord
  LIFETIME = 7.days

  class WrongAccount < StandardError; end

  belongs_to :list

  attr_reader :secret

  normalizes :email, with: ->(email) { email.strip.downcase }
  enum :role, { editor: "editor", viewer: "viewer" }, validate: true
  validates :email, presence: true
  validates :email, format: URI::MailTo::EMAIL_REGEXP, length: { maximum: 254 }, allow_blank: true
  validate(on: :create) { errors.add(:email, :taken) if list.members.exists?(email:) }

  before_validation(on: :create) { self.digest = self.class.digest(@secret = SecureRandom.base58(32)) }
  after_create { list.log!("invitation.created", id) }
  # Enqueued in the same transaction, so there's never one without the other.
  after_create { ListMailer.with(invitation: self, secret:, inviter: Current.user).invitation.deliver_later }

  scope :pending, -> { where(accepted_at: nil).where(arel_table[:created_at].gt(LIFETIME.ago)) }

  def self.digest(secret) = Digest::SHA256.hexdigest(secret)
  def self.find_pending!(secret) = pending.joins(:list).merge(List.live).find_by!(digest: digest(secret.to_s))

  def expires_at = created_at + LIFETIME

  # The lock makes sure that an invitation works only once.
  def accept!(user)
    raise WrongAccount if user.email != email
    with_lock do
      raise ActiveRecord::RecordNotFound if accepted_at
      update!(accepted_at: Time.current)
      next if list.memberships.exists?(user:)
      list.memberships.create!(user:, role:)
      list.log!("member.added", user.id)
    end
  end

  def revoke!
    transaction do
      list.log!("invitation.revoked", id)
      destroy!
    end
  end
end
