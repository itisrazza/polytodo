# For CalDAV clients, which only do HTTP Basic. The server makes these, so unlike a chosen
# password they are too long to guess and need no limit on attempts.
class AppPassword < ApplicationRecord
  belongs_to :user

  attr_reader :secret

  validates :name, presence: true, length: { maximum: 200 }

  before_validation(on: :create) { self.digest = self.class.digest(@secret = SecureRandom.base58(32)) }

  def self.digest(secret) = Digest::SHA256.hexdigest(secret)

  def self.authenticate(email, secret)
    joins(:user).includes(:user).find_by(digest: digest(secret), users: { email: User.normalize_value_for(:email, email) })
  end
end
