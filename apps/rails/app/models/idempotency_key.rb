class IdempotencyKey < ApplicationRecord
  LIFETIME = 24.hours

  class Reused < StandardError; end

  belongs_to :user

  # Call inside the transaction that does the work. A second request with the same key
  # waits here until the first commits, then gets the completed record.
  def self.claim(user:, key:, fingerprint:)
    where(user:, key:, created_at: ..LIFETIME.ago).delete_all
    insert({ id: SecureRandom.uuid_v7, user_id: user.id, key:, fingerprint:, created_at: Time.current },
           unique_by: [ :user_id, :key ], record_timestamps: false)

    find_by!(user:, key:).tap { |claimed| raise Reused if claimed.fingerprint != fingerprint }
  end

  def completed? = status.present?
end
