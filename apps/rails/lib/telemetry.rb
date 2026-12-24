# JSON logs in production, and OpenTelemetry traces and metrics when there is an endpoint to
# send them to. None of it may hold credentials, to-do text or email addresses, so routes are
# recorded instead of addresses, and SQL is left out.
module Telemetry
  class JsonFormatter < Logger::Formatter
    def call(severity, time, _program, message)
      entry = { time: time.utc.iso8601(3), level: severity.downcase, **trace }
      entry.merge!(message.is_a?(Hash) ? message : { message: message.is_a?(String) ? message : message.inspect })
      "#{entry.to_json}\n"
    end

    private

    def trace
      span = OpenTelemetry::Trace.current_span.context
      span.valid? ? { trace_id: span.hex_trace_id, span_id: span.hex_span_id } : {}
    end
  end

  # Rails describes a request over several lines, with its address and parameters.
  class Subscriber
    def self.attach
      ActiveSupport::Notifications.subscribe("process_action.action_controller") { |event| new.request(event) }
      ActiveSupport::Notifications.subscribe("perform.active_job") { |event| new.job(event) }
    end

    def request(event)
      request, error = event.payload.values_at(:request, :exception_object)
      status = event.payload[:status] || ActionDispatch::ExceptionWrapper.status_code_for_exception(error.class.name)
      attributes = { "http.request.method" => request.request_method, "http.route" => route(request),
                     "http.response.status_code" => status }
      Telemetry.measure("http.server.request.duration", event.duration / 1000, attributes)
      Rails.logger.info({ message: "request", method: request.request_method, route: route(request), status:,
                          duration_ms: event.duration.round(1), db_ms: event.payload[:db_runtime]&.round(1), request_id: request.request_id })
    end

    def job(event)
      job, error = event.payload.values_at(:job, :exception_object)
      outcome = error ? "error" : "ok"
      Telemetry.measure("job.duration", event.duration / 1000, { "job.name" => job.class.name, "job.outcome" => outcome })
      Rails.logger.info({ message: "job", job: job.class.name, job_id: job.job_id, attempt: job.executions, outcome:,
                          error: error&.class&.name, duration_ms: event.duration.round(1) }.compact)
    end

    private

    def route(request) = request.route_uri_pattern.to_s.delete_suffix("(.:format)")
  end

  # Invitation links hold a secret, and queries hold what people search for.
  class Redactor < OpenTelemetry::SDK::Trace::SpanProcessor
    def on_start(span, _context)
      span.set_attribute("url.query", "[FILTERED]") if span.attributes&.key?("url.query")
      path = span.attributes&.[]("url.path") or return
      span.set_attribute("url.path", path.sub(%r{(/invitations/)[^/]+}, '\1[FILTERED]'))
    end
  end

  # Queries outside of any request or job are only the queue and the live updates asking for
  # news, several times a second.
  class SkipPolling
    def should_sample?(kind:, parent_context:, **)
      decision = kind == :client ? OpenTelemetry::SDK::Trace::Samplers::Decision::DROP : OpenTelemetry::SDK::Trace::Samplers::Decision::RECORD_AND_SAMPLE
      OpenTelemetry::SDK::Trace::Samplers::Result.new(decision:, tracestate: OpenTelemetry::Trace.current_span(parent_context).context.tracestate)
    end

    def description = "SkipPolling"
  end

  class << self
    def configured? = ENV["OTEL_EXPORTER_OTLP_ENDPOINT"].present?

    def start
      ENV["OTEL_SERVICE_NAME"] ||= "polytodo-rails"
      ENV["OTEL_SEMCONV_STABILITY_OPT_IN"] ||= "database" # the current names, not the old ones
      OpenTelemetry::SDK.configure do |config|
        config.add_span_processor(Redactor.new)
        config.add_span_processor(OpenTelemetry::SDK::Trace::Export::BatchSpanProcessor.new(OpenTelemetry::Exporter::OTLP::Exporter.new))
        config.use "OpenTelemetry::Instrumentation::Rack", untraced_endpoints: [ "/health/live", "/health/ready" ]
        config.use "OpenTelemetry::Instrumentation::ActionPack"
        # A job belongs to the trace of the request that started it.
        config.use "OpenTelemetry::Instrumentation::ActiveJob", propagation_style: :child, span_naming: :job_class
        config.use "OpenTelemetry::Instrumentation::PG", db_statement: :omit
      end
      OpenTelemetry.tracer_provider.sampler = OpenTelemetry::SDK::Trace::Samplers.parent_based(root: SkipPolling.new)
      at_exit { [ OpenTelemetry.tracer_provider, OpenTelemetry.meter_provider ].each { |provider| provider.shutdown(timeout: 3) } }
    end

    def in_span(name, **, &) = tracer.in_span(name, **, &)
    def measure(name, value, attributes, unit: "s") = histogram(name, unit).record(value, attributes:)

    private

    def tracer = OpenTelemetry.tracer_provider.tracer("polytodo")

    def histogram(name, unit)
      (@histograms ||= Concurrent::Map.new).compute_if_absent(name) { OpenTelemetry.meter_provider.meter("polytodo").create_histogram(name, unit:) }
    end
  end
end
