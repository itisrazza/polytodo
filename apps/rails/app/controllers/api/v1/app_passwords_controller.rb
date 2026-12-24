class Api::V1::AppPasswordsController < Api::V1::BaseController
  ORDER = Keyset.new("app_passwords", "app_passwords.created_at", type: "timestamp")

  def index
    render_page(ORDER.page(current_user.app_passwords, **paging)) { |app_password| app_password_json(app_password) }
  end

  # No Idempotency-Key here: remembering the response would mean storing the password.
  def create
    app_password = current_user.app_passwords.create!(input(name: :string))
    render json: { **app_password_json(app_password), password: app_password.secret }, status: :created
  end

  def destroy
    current_user.app_passwords.find(params[:id]).destroy!
    head :no_content
  end

  private

  def app_password_json(app_password)
    { id: app_password.id, name: app_password.name, created_at: timestamp(app_password.created_at) }
  end
end
