class Api::V1::SessionsController < Api::V1::BaseController
  skip_before_action :authenticate, only: :create
  # A read-only token may still revoke itself.
  skip_before_action :require_write_access

  def create
    fields = input(email: :string, password: :string, name: :string, access: :string)
    missing = %i[email password].select { |field| fields[field].blank? }
    return invalid(missing.map { |field| { field:, code: "required" } }) if missing.any?

    user = SignInAttempt.authenticate(**fields.slice(:email, :password))
    return problem(401, "invalid_credentials") unless user

    token = user.api_tokens.create!({ name: "API sign-in", access: "write" }.merge(fields.slice(:name, :access)))
    render status: :created, json: { token: token.secret, access: token.access, user: user_json(user) }
  end

  def destroy
    current_token.destroy!
    head :no_content
  end
end
