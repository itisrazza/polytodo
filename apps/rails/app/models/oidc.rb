require "net/http"

# Signing in with an OpenID Connect provider: the authorization code flow, with PKCE.
class Oidc
  class Failed < StandardError; end

  # Never whatever the token itself names, which could be "none".
  ALGORITHMS = %w[RS256 PS256 ES256].freeze
  CACHED_FOR = 1.hour
  TIMEOUT = 5 # seconds

  class << self
    def configured? = ENV["OIDC_ISSUER"].present?
    def name = ENV.fetch("OIDC_NAME", "single sign-on")
    def instance = @instance ||= new(ENV.fetch("OIDC_ISSUER"), ENV.fetch("OIDC_CLIENT_ID"), ENV["OIDC_CLIENT_SECRET"])
  end

  attr_reader :issuer

  def initialize(issuer, client_id, client_secret)
    @issuer = issuer
    @client_id = client_id
    @client_secret = client_secret
  end

  def authorization_url(redirect_uri:, state:, nonce:, verifier:)
    url = URI(endpoint("authorization_endpoint"))
    challenge = Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)
    ours = { response_type: "code", client_id: @client_id, redirect_uri:, scope: "openid email profile", state:, nonce:,
             code_challenge: challenge, code_challenge_method: "S256" }
    url.query = [ url.query, ours.to_query ].compact.join("&")
    url.to_s
  end

  # Swaps the code for an ID token, and returns the claims in it once they've been checked.
  def claims(code:, redirect_uri:, nonce:, verifier:)
    request = Net::HTTP::Post.new(URI(endpoint("token_endpoint")))
    form = { grant_type: "authorization_code", code:, redirect_uri:, code_verifier: verifier }
    if @client_secret.present?
      request.basic_auth(*[ @client_id, @client_secret ].map { |part| URI.encode_www_form_component(part) })
    else
      form[:client_id] = @client_id
    end
    request.set_form_data(form)
    check(fetch(request)["id_token"], nonce)
  end

  private

  def check(token, nonce)
    claims, = JWT.decode(token.to_s, nil, true, algorithms: ALGORITHMS, jwks: method(:keys), leeway: 60,
                         iss: @issuer, verify_iss: true, aud: @client_id, verify_aud: true, verify_iat: true,
                         required_claims: %w[iss sub aud exp iat nonce])
    raise Failed, "nonce" unless ActiveSupport::SecurityUtils.secure_compare(claims["nonce"].to_s, nonce)
    raise Failed, "azp" if claims.key?("azp") && claims["azp"] != @client_id
    raise Failed, "sub" unless claims["sub"].is_a?(String) && claims["sub"].present?
    claims
  rescue JWT::DecodeError => error
    raise Failed, error.class.name
  end

  # The JWT library asks again, with kid_not_found, if a token is signed with a key that
  # isn't here. The provider may have changed keys since.
  def keys(options)
    @keys = nil if options[:kid_not_found] && @keys_at&.before?(10.seconds.ago)
    cached(:keys) { get(endpoint("jwks_uri")) }
  end

  def endpoint(name)
    configuration = cached(:configuration) { get("#{@issuer.chomp("/")}/.well-known/openid-configuration") }
    raise Failed, "issuer" unless configuration["issuer"] == @issuer
    url = configuration[name].to_s
    # Plain HTTP is only for a provider that is itself on it, when testing.
    raise Failed, name unless url.start_with?("https://") || (@issuer.start_with?("http://") && url.start_with?("http://"))
    url
  end

  def cached(name)
    value, at = instance_variable_get("@#{name}"), instance_variable_get("@#{name}_at")
    return value if value && at.after?(CACHED_FOR.ago)
    instance_variable_set("@#{name}_at", Time.current)
    instance_variable_set("@#{name}", yield)
  end

  def get(url) = fetch(Net::HTTP::Get.new(URI(url)))

  def fetch(request)
    request["Accept"] = "application/json"
    uri = request.uri
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: TIMEOUT, read_timeout: TIMEOUT) do |http|
      http.request(request)
    end
    raise Failed, "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
    JSON.parse(response.body).tap { |body| raise Failed, "not an object" unless body.is_a?(Hash) }
  rescue SystemCallError, SocketError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, JSON::ParserError => error
    raise Failed, error.class.name
  end
end
