# Calls to the AI provider. They're off unless AI_MODEL is set, and then only for users who
# chose to use them. Every way they can go wrong ends in Failed, for which each feature has
# something else to offer.
module Ai
  class Failed < StandardError; end

  TIMEOUT = Integer(ENV.fetch("AI_TIMEOUT", 20)) # seconds, for all of a reply
  MAX_TOKENS = 4000

  class << self
    def configured? = ENV["AI_MODEL"].present?
    def available_to?(user) = configured? && user.ai_enabled?

    # Returns the reply, and yields its pieces as they come. The data is kept apart from the
    # instructions because other people may have written it. The model has no tools, so the
    # most it can do is reply badly.
    def reply(user, task, instructions:, data:, schema: nil, &)
      Telemetry.in_span("ai #{task}", kind: :client) { |span| ask(user, task, span, instructions:, data:, schema:, &) }
    end

    private

    def ask(user, task, span, instructions:, data:, schema:)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      outcome = "error"
      raise Failed, outcome = "limit" unless AiUsage.claim(user)

      text = +""
      stream = client.messages.stream(
        model: ENV.fetch("AI_MODEL"), max_tokens: MAX_TOKENS, system_: instructions,
        messages: [ { role: "user", content: data.to_json } ],
        output_config: { effort: "low", format: schema && { type: "json_schema", schema: } }.compact
      )
      stream.text.each do |piece|
        text << piece
        yield piece if block_given?
      end
      message = stream.accumulated_message
      # Such as a refusal, or a reply that was cut short.
      raise Failed, outcome = message.stop_reason.to_s unless message.stop_reason == :end_turn
      outcome = "ok"
      text
    rescue Failed
      raise
    rescue StandardError => error # a broken reply can raise anything
      outcome = error.class.name.demodulize.underscore
      raise Failed, outcome
    ensure
      stream&.close
      record(span, task, outcome, message&.usage, started)
    end

    # A retry would take longer than anyone waits.
    def client
      @client ||= Anthropic::Client.new(api_key: ENV.fetch("ANTHROPIC_API_KEY"), base_url: ENV["ANTHROPIC_BASE_URL"].presence,
                                        timeout: TIMEOUT, max_retries: 0, open_telemetry: false)
    end

    def record(span, task, outcome, usage, started)
      seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      tokens = { "input" => usage&.input_tokens.to_i, "output" => usage&.output_tokens.to_i }
      attributes = { "ai.task" => task, "ai.outcome" => outcome }
      span.add_attributes(attributes.merge(tokens.transform_keys { |type| "gen_ai.usage.#{type}_tokens" }))
      Telemetry.measure("ai.duration", seconds, attributes)
      tokens.each { |type, count| Telemetry.measure("ai.tokens", count, { **attributes, "gen_ai.token.type" => type }, unit: "{token}") }
      Rails.logger.info({ message: "ai", task:, outcome:, duration_ms: (seconds * 1000).round, input_tokens: tokens["input"], output_tokens: tokens["output"] })
    end
  end
end
