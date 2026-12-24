class Passkey < ApplicationRecord
  class Refused < StandardError; end

  belongs_to :user

  validates :name, presence: true, length: { maximum: 200 }
  validates :external_id, uniqueness: true

  # A passkey takes the place of a password, so the device must check that it's really its
  # owner, with a PIN or fingerprint for example.
  VERIFICATION = "required"

  class << self
    def creation_options(user)
      WebAuthn::Credential.options_for_create(
        user: { id: handle(user), name: user.email, display_name: user.name },
        exclude: user.passkeys.pluck(:external_id),
        authenticator_selection: { resident_key: "required", user_verification: VERIFICATION }
      )
    end

    def request_options = WebAuthn::Credential.options_for_get(user_verification: VERIFICATION)

    def register!(user, credential, challenge:, name:)
      credential = check do
        WebAuthn::Credential.from_create(credential).tap { |created| created.verify(challenge, user_verification: true) }
      end
      user.passkeys.create!(name:, external_id: credential.id, public_key: credential.public_key, sign_count: credential.sign_count)
    end

    # Returns the user, or nil if we don't know the passkey.
    def authenticate(credential, challenge:)
      credential = check { WebAuthn::Credential.from_get(credential) }
      passkey = find_by(external_id: credential.id) or return
      return if credential.user_handle && credential.user_handle != handle(passkey.user)

      passkey.with_lock do
        check { credential.verify(challenge, public_key: passkey.public_key, sign_count: passkey.sign_count, user_verification: true) }
        passkey.update!(sign_count: credential.sign_count, last_used_at: Time.current)
      end
      passkey.user
    end

    private

    # Given nonsense, the library fails in all sorts of ways besides its own errors.
    def check
      yield
    rescue StandardError
      raise Refused
    end

    def handle(user) = WebAuthn.standard_encoder.encode(user.id)
  end
end
