require_relative "boot"

require "rails"
# Pick the frameworks you want:
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "active_storage/engine"
require "action_controller/railtie"
require "action_mailer/railtie"
# require "action_mailbox/engine"
# require "action_text/engine"
require "action_view/railtie"
# require "action_cable/engine"
require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module Polytodo
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    # These are loaded by their initializers, the first only in test mode.
    config.autoload_lib(ignore: %w[assets test_mode.rb telemetry.rb])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    # Kept in the same database as everything else, so a job is enqueued if and only if the
    # change that needs it is committed.
    config.active_job.queue_adapter = :solid_queue
    config.solid_queue.preserve_finished_jobs = false

    # Where the app is reached, for links in emails.
    config.x.app_url = URI(ENV.fetch("APP_URL", "http://localhost:3000"))
    config.action_mailer.default_url_options = {
      host: config.x.app_url.host, port: config.x.app_url.port, protocol: config.x.app_url.scheme
    }
    config.action_mailer.smtp_settings = URI(ENV.fetch("SMTP_URL", "smtp://localhost:1025")).then do |smtp|
      { address: smtp.host, port: smtp.port || 25, user_name: smtp.user && URI.decode_uri_component(smtp.user),
        password: smtp.password && URI.decode_uri_component(smtp.password) }.compact
    end

    # Files are only served by our own controllers, and are never looked into.
    config.active_storage.service = ENV["S3_BUCKET"].present? ? :s3 : :local
    config.active_storage.draw_routes = false
    config.active_storage.track_variants = false
    config.active_storage.variant_processor = :disabled
    config.active_storage.analyzers = []
    config.active_storage.previewers = []

    # Don't generate system test files.
    config.generators.system_tests = nil
  end
end
