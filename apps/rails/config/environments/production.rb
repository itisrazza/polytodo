require "active_support/core_ext/integer/time"
require "telemetry"

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.

  # Code is not reloaded between requests.
  config.enable_reloading = false

  # Eager load code on boot for better performance and memory savings (ignored by Rake tasks).
  config.eager_load = true

  # Full error reports are disabled.
  config.consider_all_requests_local = false

  # Turn on fragment caching in view templates.
  config.action_controller.perform_caching = true

  # Cache assets for far-future expiry since they are all digest stamped.
  config.public_file_server.headers = { "cache-control" => "public, max-age=#{1.year.to_i}" }

  # Enable serving of images, stylesheets, and JavaScripts from an asset server.
  # config.asset_host = "http://assets.example.com"

  # Assume all access to the app is happening through a SSL-terminating reverse proxy.
  config.assume_ssl = ENV["INSECURE_HTTP"] != "1"

  # INSECURE_HTTP=1 is only for trying the production image locally.
  # Force all access to the app over SSL, use Strict-Transport-Security, and use secure cookies.
  config.force_ssl = ENV["INSECURE_HTTP"] != "1"

  # Skip http-to-https redirect for the health checks.
  config.ssl_options = { redirect: { exclude: ->(request) { request.path.start_with?("/health/") } } }

  # Log to STDOUT as JSON. Rails' own lines have addresses in them, of requests and of people,
  # so they make way for those in lib/telemetry.rb.
  config.logger = Logger.new(STDOUT).tap { |logger| logger.formatter = Telemetry::JsonFormatter.new }
  config.middleware.delete Rails::Rack::Logger
  config.after_initialize do
    %i[action_controller action_view active_job action_mailer active_storage].each do |part|
      require "#{part}/log_subscriber"
      "#{part}/log_subscriber".camelize.constantize.detach_from(part)
    end
  end

  # Change to "debug" to log everything (including potentially personally-identifiable information!).
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")

  # Prevent health checks from clogging up the logs.
  config.silence_healthcheck_path = "/health/live"

  # Don't log any deprecations.
  config.active_support.report_deprecations = false

  # Replace the default in-process memory cache store with a durable alternative.
  # config.cache_store = :mem_cache_store


  # Enable locale fallbacks for I18n (makes lookups for any locale fall back to
  # the I18n.default_locale when a translation cannot be found).
  config.i18n.fallbacks = true

  # Do not dump schema after migrations.
  config.active_record.dump_schema_after_migration = false

  # Only use :id for inspections in production.
  config.active_record.attributes_for_inspect = [ :id ]

  # Enable DNS rebinding protection and other `Host` header attacks.
  # config.hosts = [
  #   "example.com",     # Allow requests from example.com
  #   /.*\.example\.com/ # Allow requests from subdomains like `www.example.com`
  # ]
  #
  # Skip DNS rebinding protection for the default health check endpoint.
  # config.host_authorization = { exclude: ->(request) { request.path == "/health/live" } }
end
