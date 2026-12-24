# What a passkey signs, kept in the session between asking and checking.
module PasskeyChallenges
  LIFETIME = 5.minutes

  extend ActiveSupport::Concern

  included do
    rescue_from(Passkey::Refused, with: :refuse_passkey)
  end

  private

  def remember_challenge(options)
    session[:passkey] = { "challenge" => options.challenge, "until" => LIFETIME.from_now.to_i }
    render json: options
  end

  # Each can only be used once.
  def take_challenge
    kept = session.delete(:passkey)
    raise Passkey::Refused unless kept && kept["until"] > Time.current.to_i
    kept["challenge"]
  end

  # Rails' own reading of JSON is turned off, for the sake of the API.
  def body
    @body ||= JSON.parse(request.raw_post).tap { |body| raise ActionController::BadRequest unless body.is_a?(Hash) && body["credential"].is_a?(Hash) }
  rescue JSON::ParserError
    raise ActionController::BadRequest
  end

  def credential = body["credential"]

  def refuse_passkey = render(json: { error: "That passkey didn't work." }, status: :unprocessable_content)
end
