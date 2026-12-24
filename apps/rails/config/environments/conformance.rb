# Production settings, adjusted so that the conformance tests can run over plain HTTP.
require_relative "production"

Rails.application.configure do
  config.assume_ssl = false
  config.force_ssl = false
  config.assets.server = true
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "warn")
end
