class SessionsController < ApplicationController
  allow_signed_out only: %i[new create]

  def new; end

  def create
    credentials = params.permit(:email, :password)
    user = SignInAttempt.authenticate(email: credentials[:email], password: credentials[:password])
    return sign_in(user) if user

    refuse "That email and password don't match.", :unprocessable_content
  rescue SignInAttempt::TooMany => error
    response.headers["Retry-After"] = error.retry_after.to_s
    refuse "Too many attempts. Try again in a few minutes.", :too_many_requests
  end

  def destroy = sign_out

  private

  def refuse(message, status)
    flash.now[:alert] = message
    render :new, status:
  end
end
