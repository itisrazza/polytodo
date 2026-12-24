# See https://puma.io/puma/Puma/DSL.html
threads_count = ENV.fetch("RAILS_MAX_THREADS", 3)
threads threads_count, threads_count
workers ENV.fetch("WEB_CONCURRENCY", 0)
port ENV.fetch("PORT", 3000)

# Puma refuses the WebDAV methods by default.
supported_http_methods Puma::Const::SUPPORTED_HTTP_METHODS + %w[PROPFIND REPORT MKCALENDAR]

# Enough for the largest attachment and what surrounds it.
http_content_length_limit 30 * 1024 * 1024

# On SIGTERM, finish requests that are running, but don't wait for longer than this.
force_shutdown_after 25

# Runs the jobs beside the web server. In production, run bin/jobs separately instead.
plugin :solid_queue if ENV["JOBS_IN_WEB"] == "1"

plugin :tmp_restart
pidfile ENV["PIDFILE"] if ENV["PIDFILE"]
