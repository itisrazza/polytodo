class PasskeysController < ApplicationController
  include PasskeyChallenges

  def options = remember_challenge(Passkey.creation_options(current_user))

  def create
    Passkey.register!(current_user, credential, challenge: take_challenge, name: body["name"].to_s)
    flash[:notice] = "Passkey added."
    render json: { location: settings_path }, status: :created
  rescue ActiveRecord::RecordInvalid => error
    render json: { error: error.record.errors.full_messages.to_sentence }, status: :unprocessable_content
  end

  def destroy
    current_user.passkeys.find(params[:id]).destroy!
    redirect_to settings_path, notice: "Passkey removed.", status: :see_other
  end
end
