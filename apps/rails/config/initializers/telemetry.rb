require "telemetry"

# In this order, so that what's logged at the end of a job still belongs to its trace.
Telemetry::Subscriber.attach
Telemetry.start if Telemetry.configured?

# Postgres repeats the values in a row when it refuses one, and errors end up in the logs.
ActiveSupport.on_load(:active_record_postgresqladapter) do
  prepend(Module.new do
    private

    def configure_connection
      super
      @raw_connection.set_error_verbosity(PG::PQERRORS_TERSE)
    end
  end)
end
