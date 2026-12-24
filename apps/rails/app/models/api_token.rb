class ApiToken < ApplicationRecord
  belongs_to :user

  attr_reader :secret

  enum :access, { read: "read", write: "write" }, prefix: true, validate: true
  validates :name, presence: true, length: { maximum: 200 }

  before_validation :generate_secret, on: :create

  # Tokens last until they're revoked.
  scope :active, -> { all }

  def self.authenticate(secret) = find_by(digest: digest(secret))

  # The secret is long and random, so a fast hash is enough.
  def self.digest(secret) = Digest::SHA256.hexdigest(secret)

  private

  def generate_secret
    @secret = "ptd_#{SecureRandom.base58(40)}"
    self.digest = self.class.digest(@secret)
  end
end
