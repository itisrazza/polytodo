if ENV["POLYTODO_TEST_MODE"] == "1"
  abort "POLYTODO_TEST_MODE must not be set in production" if Rails.env.production?

  require_relative "../../lib/test_mode"
  Rails.application.config.middleware.use TestMode::Middleware
end
