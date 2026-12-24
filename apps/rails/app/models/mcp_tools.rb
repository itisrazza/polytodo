# What an agent can do. Each tool is a request to the JSON API, made inside the app, so
# both have the same rules.
module McpTools
  SOURCE = "polytodo.source" # tells the API who is asking; a real request can't set it

  # The gem would describe missing arguments in its own words.
  class Arguments < MCP::Tool::InputSchema
    def missing_required_arguments?(_) = false
  end

  ADVICE = {
    "version_mismatch" => "The to-do has changed since you read it. Read it again with get_todo, check that your change still makes sense, and retry with its new version.",
    "read_only_token" => "This token can only read. The user can create one that can write in Settings.",
    "forbidden" => "The user's role in this list doesn't allow that."
  }.freeze

  class << self
    private

    def object(properties, required: properties.keys) = { type: "object", properties:, required: required.map(&:to_s), additionalProperties: false }
    def page_of(item) = object({ items: { type: "array", items: item }, next_cursor: { type: %w[string null] } })

    def tool(name, method, path, description, arguments, output:, required: [], hints: {})
      in_path = path.scan(/\{(\w+)\}/).flatten.map(&:to_sym)
      required = in_path | required
      read_only = method == "GET"
      MCP::Tool.define(name:, description:, input_schema: Arguments.new(object(arguments, required:)), output_schema: output,
                       annotations: { read_only_hint: read_only, destructive_hint: false, idempotent_hint: read_only, open_world_hint: false, **hints }) do |server_context:, **given|
        errors = McpTools.check(given, arguments, required)
        next McpTools.failure(status: 422, title: "Unprocessable Content", code: "invalid", errors:) if errors.any?
        McpTools.request(method, path.gsub(/\{(\w+)\}/) { given[$1.to_sym] }, given.except(*in_path), server_context[:authorization])
      end
    end
  end

  # Only what can't be left to the API: arguments that don't end up in a body, where it
  # would look for them.
  def self.check(given, arguments, required)
    (given.keys - arguments.keys).map { |field| { field:, code: "unknown_field" } } +
      required.select { |field| given[field].nil? }.map { |field| { field:, code: "required" } } +
      given.compact.filter_map do |field, value|
        type = arguments[field]
        fits = if type == VERSION then value.is_a?(Integer)
        elsif type == IDEMPOTENCY_KEY then value.is_a?(String)
        elsif required.include?(field) && type&.dig(:format) == "uuid" then value.is_a?(String) && value.match?(Api::V1::BaseController::UUID)
        else true
        end
        { field:, code: "invalid" } unless fits
      end
  end

  def self.request(method, path, arguments, authorization)
    version, key = arguments.delete(:version), arguments.delete(:idempotency_key)
    options = { method:, "HTTP_AUTHORIZATION" => authorization, SOURCE => "mcp" }
    options["HTTP_IF_MATCH"] = %("#{version}") if version
    options["HTTP_IDEMPOTENCY_KEY"] = key if key
    if method == "GET"
      path += "?#{arguments.to_query}"
    else
      # In order, so that a repeated request is recognised as the same one.
      options[:input] = arguments.sort.to_h.to_json
    end

    status, _, body = Rails.application.routes.call(Rack::MockRequest.env_for("/api/v1#{path}", options))
    text = +""
    body.each { |part| text << part }
    body.close if body.respond_to?(:close)
    result = text.empty? ? { deleted: true } : JSON.parse(text, symbolize_names: true)
    status < 400 ? respond(result, structured_content: result) : failure(**result)
  end

  def self.failure(**problem) = respond({ **problem, detail: ADVICE[problem[:code]] }.compact, error: true)
  def self.respond(result, **) = MCP::Tool::Response.new([ { type: "text", text: result.to_json } ], **)

  ID = { type: "string", format: "uuid" }.freeze
  TIMESTAMP = { type: "string", format: "date-time" }.freeze
  VERSION = { type: "integer", description: "The version of the to-do you last read" }.freeze
  IDEMPOTENCY_KEY = { type: "string", minLength: 1, maxLength: 255, description: "Any unique text. Retrying with the same one won't add a second to-do." }.freeze
  PAGING = { cursor: { type: "string", description: "next_cursor from the page before" }, limit: { type: "integer", minimum: 1, maximum: 200 } }.freeze

  STATUS = { type: "string", enum: Todo.statuses.keys }.freeze
  PRIORITY = { type: "string", enum: Todo.priorities.keys }.freeze
  DUE = {
    description: "Either a date, or a wall-clock time in an IANA time zone",
    anyOf: [
      object({ date: { type: "string", format: "date" } }),
      object({ local: { type: "string", description: "Such as 2026-03-10T20:00:00" }, time_zone: { type: "string", description: "Such as Europe/London" } }),
      { type: "null" }
    ]
  }.freeze
  FIELDS = {
    title: { type: "string", minLength: 1, maxLength: 500 },
    description: { type: %w[string null], maxLength: 20_000 },
    status: STATUS,
    priority: PRIORITY,
    due: DUE,
    recurrence: { type: %w[string null], description: "An iCalendar RRULE, such as FREQ=WEEKLY;BYDAY=MO. Needs a due date." },
    assignee_id: { type: %w[string null], format: "uuid", description: "The user_id of a member of the list" },
    estimate_minutes: { type: "integer", minimum: 0, maximum: 100_000, description: "How long it should take, or 0 if that isn't known" }
  }.freeze

  TODO = object({ id: ID, list_id: ID, **FIELDS, description: { type: "string" }, completed_at: { type: %w[string null], format: "date-time" },
                  version: { type: "integer" }, created_at: TIMESTAMP, updated_at: TIMESTAMP }).freeze
  ROLE = { type: "string", enum: Membership.roles.keys }.freeze
  LIST = object({ id: ID, name: { type: "string" }, colour: { type: "string" }, role: ROLE, version: { type: "integer" },
                  created_at: TIMESTAMP, updated_at: TIMESTAMP }).freeze
  MEMBER = object({ user_id: ID, name: { type: "string" }, email: { type: "string" }, role: ROLE }).freeze
  RECOMMENDATIONS = object({ date: { type: "string", format: "date" },
                             items: { type: "array", items: object({ todo: TODO, score: { type: "integer" }, reasons: { type: "array", items: { type: "string" } } }) } }).freeze

  ALL = [
    tool("list_lists", "GET", "/lists", "Lists the user can read, with the user's role in each. Viewers can't change to-dos.", PAGING, output: page_of(LIST)),
    tool("list_members", "GET", "/lists/{list_id}/members", "Members of a list, for choosing an assignee.", { list_id: ID, **PAGING }, output: page_of(MEMBER)),
    tool("list_todos", "GET", "/lists/{list_id}/todos", "To-dos in a list, filtered and sorted.", {
      list_id: ID, status: STATUS, priority: PRIORITY,
      assignee_id: { type: "string", description: "A user_id, or none for to-dos that nobody is assigned to" },
      due_after: { **TIMESTAMP, description: "Due at this time or later" }, due_before: { **TIMESTAMP, description: "Due before this time" },
      sort: { type: "string", enum: TodoQuery::SORTS.keys, description: "A minus sign reverses the order" }, **PAGING
    }, output: page_of(TODO)),
    tool("search_todos", "GET", "/search", "To-dos in any list whose title or description has all of the given words, newest first.",
         { q: { type: "string", minLength: 1, maxLength: Search::LONGEST }, **PAGING }, required: %i[q], output: page_of(TODO)),
    tool("get_todo", "GET", "/todos/{todo_id}", "One to-do, with its current version.", { todo_id: ID }, output: TODO),
    tool("get_recommendations", "GET", "/recommendations/today", "What the user could work on today, best first, with scores and reasons.", {}, output: RECOMMENDATIONS),
    tool("create_todo", "POST", "/lists/{list_id}/todos", "Adds a to-do to a list.", { list_id: ID, **FIELDS, idempotency_key: IDEMPOTENCY_KEY },
         required: %i[title], output: TODO),
    tool("update_todo", "PATCH", "/todos/{todo_id}", "Changes the given fields of a to-do and leaves the rest. Null clears a field. Completing a repeating to-do moves it to its next date.",
         { todo_id: ID, version: VERSION, **FIELDS }, required: %i[version], output: TODO, hints: { destructive_hint: true }),
    tool("delete_todo", "DELETE", "/todos/{todo_id}", "Moves a to-do to the trash, where it can be restored for 30 days.",
         { todo_id: ID, version: VERSION }, required: %i[version], output: object({ deleted: { type: "boolean" } }), hints: { destructive_hint: true }),
    tool("restore_todo", "POST", "/todos/{todo_id}/restore", "Brings a deleted to-do back from the trash.", { todo_id: ID }, output: TODO, hints: { idempotent_hint: true })
  ].freeze
end
