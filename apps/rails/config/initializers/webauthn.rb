WebAuthn.configure do |config|
  url = Rails.configuration.x.app_url
  config.allowed_origins = [ url.origin ]
  config.rp_id = url.host
  config.rp_name = "Polytodo"
end
