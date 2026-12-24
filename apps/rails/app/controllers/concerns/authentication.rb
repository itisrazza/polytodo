module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_sign_in
    helper_method :current_user
  end

  class_methods do
    def allow_signed_out(**) = skip_before_action(:require_sign_in, **)
  end

  private

  def current_user = current_session&.user

  def current_session
    return @current_session if defined?(@current_session)
    id = cookies.signed[:session_id]
    @current_session = id && Session.active.includes(:user).find_by(id:)
  end

  def require_sign_in
    if current_user
      Current.user = current_user
      Current.source = "web"
      return
    end
    session[:return_to] = request.fullpath if request.get? || request.head?
    redirect_to sign_in_path
  end

  # Each sign-in is a new session, and nothing carries over from before it.
  def sign_in(user)
    return_to = session[:return_to]
    current_session&.destroy!
    reset_session
    @current_session = user.sessions.create!
    cookies.signed[:session_id] = { value: @current_session.id, httponly: true, same_site: :lax,
                                    secure: request.ssl?, expires: Session::LIFETIME }
    redirect_to return_to || root_path, status: :see_other
  end

  def sign_out
    current_session.destroy!
    cookies.delete(:session_id)
    reset_session
    redirect_to sign_in_path, status: :see_other
  end
end
