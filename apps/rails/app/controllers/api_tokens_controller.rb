class ApiTokensController < ApplicationController
  include ShowsSecrets

  def create
    token = ApiToken.new(user: current_user, **params.expect(api_token: %i[name access]))
    @token = token unless token.valid?
    show_secret token
  end

  def destroy
    current_user.api_tokens.find(params[:id]).destroy!
    redirect_to settings_path, notice: "Token revoked.", status: :see_other
  end
end
