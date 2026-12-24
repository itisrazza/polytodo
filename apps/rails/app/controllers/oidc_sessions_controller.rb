# Signing in through the OpenID Connect provider, and linking an account there to one here.
class OidcSessionsController < ApplicationController
  allow_signed_out only: %i[new callback]
  before_action { raise ActiveRecord::RecordNotFound unless Oidc.configured? }
  before_action :set_pending, only: %i[link confirm]

  rescue_from(Oidc::Failed) do |error|
    logger.warn("OpenID Connect sign-in failed: #{error.message}")
    refuse "Signing in with #{Oidc.name} didn't work. Try again."
  end

  PENDING_FOR = 10.minutes

  def new
    attempt = { state: SecureRandom.urlsafe_base64(32), nonce: SecureRandom.urlsafe_base64(32), verifier: SecureRandom.urlsafe_base64(48) }
    url = Oidc.instance.authorization_url(redirect_uri: oidc_callback_url, **attempt)
    session[:oidc] = attempt.stringify_keys
    redirect_to url, allow_other_host: true
  end

  def callback
    attempt = session.delete(:oidc)
    unless attempt && ActiveSupport::SecurityUtils.secure_compare(params[:state].to_s, attempt["state"])
      raise Oidc::Failed, "state"
    end
    raise Oidc::Failed, "declined" if params[:code].blank?

    claims = Oidc.instance.claims(code: params[:code].to_s, redirect_uri: oidc_callback_url, nonce: attempt["nonce"], verifier: attempt["verifier"])
    identity = Identity.find_by(issuer: Oidc.instance.issuer, subject: claims["sub"])
    if identity
      sign_in identity.user
    elsif current_user || User.exists?(email: claims["email"].to_s)
      ask_to_link claims
    else
      sign_up claims
    end
  end

  def link; end

  def confirm
    session.delete(:pending_identity)
    current_user.identities.create!(issuer: @pending["issuer"], subject: @pending["subject"], email: @pending["email"], created_at: Time.current)
    redirect_to settings_path, notice: "You can now sign in with #{Oidc.name}.", status: :see_other
  rescue ActiveRecord::RecordNotUnique
    redirect_to settings_path, alert: "That account is already linked.", status: :see_other
  end

  private

  # Anyone could claim an address at some providers. So it has to be verified, and then
  # it's only linked by someone who can already sign in to the account here.
  def ask_to_link(claims)
    unless claims["email_verified"] == true
      return refuse "There's already an account for that email address, and #{Oidc.name} hasn't verified that it's yours."
    end

    session[:pending_identity] = { "issuer" => Oidc.instance.issuer, "subject" => claims["sub"], "email" => claims["email"],
                                   "until" => PENDING_FOR.from_now.to_i }
    return redirect_to oidc_link_path if current_user
    session[:return_to] = oidc_link_path
    redirect_to sign_in_path, notice: "You already have an account. Sign in to it to link it with #{Oidc.name}."
  end

  def sign_up(claims)
    email, name, zone = claims.values_at("email", "name", "zoneinfo")
    user = User.new(email: email.to_s, name: name.to_s.first(200).presence || email.to_s.split("@").first,
                    time_zone: Due.zone?(zone) ? zone : "UTC", password: SecureRandom.base58(40))
    user.identities.build(issuer: Oidc.instance.issuer, subject: claims["sub"], email:, created_at: Time.current)
    raise Oidc::Failed, "account details" unless user.save
    sign_in user
  end

  def set_pending
    @pending = session[:pending_identity]
    redirect_to settings_path, alert: "That took too long. Try again." unless @pending && @pending["until"] > Time.current.to_i
  end

  def refuse(message) = redirect_to(current_user ? settings_path : sign_in_path, alert: message)
end
