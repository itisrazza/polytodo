class RegistrationsController < ApplicationController
  allow_signed_out

  def new = @user = User.new

  def create
    @user = User.new(params.expect(user: %i[name email password time_zone]))
    @user.save ? sign_in(@user) : render(:new, status: :unprocessable_content)
  end
end
