# Checks passwords, limiting the failures allowed for each email address. Counting in the
# database makes the limit hold across app instances.
class SignInAttempt < ApplicationRecord
  LIMIT = 10
  WINDOW = 15.minutes

  class TooMany < StandardError
    attr_reader :retry_after

    def initialize(retry_after)
      @retry_after = retry_after
      super("Too many failed sign-in attempts")
    end
  end

  class << self
    def authenticate(email:, password:)
      email = User.normalize_value_for(:email, email.to_s)
      attempts = where(email_digest: Digest::SHA256.hexdigest(email))
      record(attempts)

      user = User.authenticate_by(email:, password:) if password.to_s.bytesize <= 72
      attempts.delete_all if user
      user
    end

    private

    # Recorded before the password is checked, so parallel guesses can't outrun the count.
    def record(attempts)
      transaction do
        lock_name = connection.quote(attempts.where_values_hash["email_digest"])
        connection.execute("SELECT pg_advisory_xact_lock(hashtextextended(#{lock_name}, 0))")

        attempts.where(created_at: ..WINDOW.ago).delete_all
        if attempts.count >= LIMIT
          raise TooMany, (attempts.minimum(:created_at) + WINDOW - Time.current).ceil
        end
        attempts.create!
      end
    end
  end
end
