require "active_support/testing/time_helpers"

# Hooks for the conformance tests, described in spec/operations.md.
module TestMode
  mattr_accessor :applied_clock
  LOCK = Mutex.new
  TRAVELLER = Object.new.extend(ActiveSupport::Testing::TimeHelpers)

  class << self
    # Kept in the database so that every app instance agrees on the time.
    def clock=(time)
      connection.execute("DELETE FROM test_clock")
      connection.exec_update("INSERT INTO test_clock VALUES ($1)", "Clock", [ time.iso8601(3) ]) if time
    end

    def clock
      create_clock_table
      connection.select_value("SELECT now FROM test_clock")&.then { |now| Time.iso8601(now) }
    end

    def reset
      # The job queue stays, because its processes keep track of themselves there.
      tables = connection.tables.reject { |name| name.match?(/\A(schema_migrations|ar_internal_metadata|solid_queue_.*)\z/) }
      connection.execute("TRUNCATE #{tables.map { |table| connection.quote_table_name(table) }.join(", ")}")
    end

    def apply_clock
      time = clock
      LOCK.synchronize do
        next if time == applied_clock
        time ? TRAVELLER.travel_to(time, with_usec: true) : TRAVELLER.travel_back
        self.applied_clock = time
      end
    end

    private

    def connection = ActiveRecord::Base.connection

    def create_clock_table
      @clock_table ||= connection.execute("CREATE TABLE IF NOT EXISTS test_clock (now text NOT NULL)")
    end
  end

  class Middleware
    def initialize(app) = @app = app

    def call(env)
      path = env["PATH_INFO"]
      return @app.call(env) if path.start_with?("/health/", "/assets/")

      case [ env["REQUEST_METHOD"], path ]
      in [ "POST", "/__test__/reset" ]
        TestMode.clock
        TestMode.reset
      in [ "POST", "/__test__/clock" ]
        now = JSON.parse(env["rack.input"].read).fetch("now")
        TestMode.clock
        TestMode.clock = now && Time.iso8601(now)
      in [ "POST", %r{\A/__test__/jobs/(recommendations|reminders|sweep)\z} ]
        TestMode.apply_clock
        Rails.application.executor.wrap { "#{path.split("/").last.camelize}Job".constantize.perform_now }
      else
        TestMode.apply_clock
        return @app.call(env)
      end
      [ 204, {}, [] ]
    end
  end
end
