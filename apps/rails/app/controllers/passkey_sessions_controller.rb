class PasskeySessionsController < ApplicationController
  include PasskeyChallenges

  allow_signed_out

  def options = remember_challenge(Passkey.request_options)

  def create
    user = Passkey.authenticate(credential, challenge: take_challenge) or return refuse_passkey
    render json: { location: start_session(user) }
  end
end
