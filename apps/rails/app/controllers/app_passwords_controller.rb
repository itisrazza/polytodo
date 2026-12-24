class AppPasswordsController < ApplicationController
  include ShowsSecrets

  def create
    app_password = AppPassword.new(user: current_user, **params.expect(app_password: %i[name]))
    @app_password = app_password unless app_password.valid?
    show_secret app_password
  end

  def destroy
    current_user.app_passwords.find(params[:id]).destroy!
    redirect_to settings_path, notice: "App password revoked.", status: :see_other
  end
end
