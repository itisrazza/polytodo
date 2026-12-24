class Api::V1::UsersController < Api::V1::BaseController
  skip_before_action :authenticate, :require_write_access, only: :create

  def create
    user = User.new(input(email: :string, name: :string, password: :string, time_zone: :string))
    user.save or raise ActiveRecord::RecordInvalid, user
    render json: user_json(user), status: :created
  end

  def show = render(json: user_json(current_user))

  def update
    current_user.update!(input(name: :string, time_zone: :string))
    show
  end
end
