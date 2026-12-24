class SettingsController < ApplicationController
  def show
    @user = current_user
  end

  def update
    @user = current_user
    if @user.update(params.expect(user: %i[name time_zone ai_enabled]))
      redirect_to settings_path, notice: "Settings saved.", status: :see_other
    else
      render :show, status: :unprocessable_content
    end
  end
end
