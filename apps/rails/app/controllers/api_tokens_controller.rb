class ApiTokensController < ApplicationController
  def create
    @user = current_user
    @token = ApiToken.new(user: current_user, **params.expect(api_token: %i[name access]))
    # Rendered rather than redirected, so the secret is never stored anywhere.
    @secret = @token.secret if @token.save
    @token = ApiToken.new if @secret
    response.headers["Cache-Control"] = "no-store"
    render "settings/show", status: @secret ? :created : :unprocessable_content
  end

  def destroy
    current_user.api_tokens.find(params[:id]).destroy!
    redirect_to settings_path, notice: "Token revoked.", status: :see_other
  end
end
