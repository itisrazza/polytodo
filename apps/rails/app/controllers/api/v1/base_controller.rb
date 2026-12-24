class Api::V1::BaseController < ActionController::API
  class Problem < StandardError
    attr_reader :status, :code, :errors, :headers

    def initialize(status, code, errors: nil, headers: {})
      @status = status
      @code = code
      @errors = errors
      @headers = headers
      super(code)
    end
  end

  # Active Model's names for validation failures, and the ones the spec uses.
  CODES = { blank: "required", taken: "taken", too_long: "too_long", too_short: "too_short",
            password_too_long: "too_long" }.freeze

  UUID = /\A\h{8}(-\h{4}){3}-\h{12}\z/

  before_action :authenticate
  before_action :require_write_access, unless: -> { request.get? || request.head? }

  rescue_from Problem, with: :render_problem
  rescue_from(ActionController::BadRequest, Rack::Multipart::MultipartPartLimitError, EOFError) { problem 400, "bad_request" }
  rescue_from(ActiveRecord::RecordNotFound) { problem 404, "not_found" }
  rescue_from(Todo::UidInUse) { problem 409, "uid_in_use" }
  rescue_from(Forbidden) { problem 403, "forbidden" }
  rescue_from(ActiveRecord::StaleObjectError) { problem 412, "version_mismatch" }
  rescue_from(ActiveRecord::RecordInvalid) do |error|
    invalid error.record.errors.map { |e| { field: e.attribute, code: CODES.fetch(e.type, "invalid") } }.uniq
  end
  rescue_from(TodoQuery::Invalid) { |error| invalid_field error.field }
  rescue_from(Keyset::InvalidCursor) { invalid_field :cursor }
  rescue_from(IdempotencyKey::Reused) { problem 422, "idempotency_key_reused" }
  rescue_from(SignInAttempt::TooMany) do |error|
    problem 429, "too_many_attempts", headers: { "Retry-After" => error.retry_after.to_s }
  end

  def route_not_found = problem(404, "not_found")

  private

  attr_reader :current_token

  def current_user = current_token.user

  def authenticate
    secret = request.authorization.to_s[/\ABearer +(\S+)\z/i, 1]
    @current_token = ApiToken.includes(:user).authenticate(secret) if secret
    return problem(401, "unauthenticated", headers: { "WWW-Authenticate" => "Bearer" }) unless @current_token
    Current.user = current_user
    Current.source = request.env.fetch(McpTools::SOURCE, "api")
  end

  def require_write_access
    problem 403, "read_only_token" if current_token.access_read?
  end

  # Reads the JSON body, allowing only the given fields and checking their types. Rules
  # about the values belong to the models.
  def input(**types)
    fields = parse_body
    errors = (fields.keys - types.keys.map(&:to_s)).map { |field| { field:, code: "unknown_field" } }

    values = types.filter_map do |field, type|
      next unless fields.key?(field.to_s)
      [ field, read_field(fields[field.to_s], type) ]
    rescue ArgumentError, Due::Invalid
      errors << { field:, code: fields[field.to_s].nil? ? "required" : "invalid" }
      nil
    end
    raise Problem.new(422, "invalid", errors:) if errors.any?
    values.to_h
  end

  def read_field(value, type)
    case type
    when :string
      raise ArgumentError unless value.is_a?(String) && value.valid_encoding? && value.exclude?("\0")
      value
    when :nullable_string then value && read_field(value, :string)
    when :id
      # Null stays null; anything else that can't be an ID is refused here.
      value && read_field(value, :string).tap { |id| raise ArgumentError unless id.match?(UUID) }
    when :clearable_string then value.nil? ? "" : read_field(value, :string)
    when :integer then value.is_a?(Integer) ? value : raise(ArgumentError)
    when :due then value && Due.from_json(value)
    end
  end

  def parse_body
    text = request.raw_post.dup.force_encoding(Encoding::UTF_8)
    body = JSON.parse(text) if text.valid_encoding?
    body.is_a?(Hash) ? body : raise(Problem.new(400, "malformed_json"))
  rescue JSON::ParserError
    raise Problem.new(400, "malformed_json")
  end

  # The version is checked again when saving, in case of a change in between.
  def check_version(record)
    header = request.headers["If-Match"]
    raise Problem.new(428, "version_required") if header.blank?
    return if header.strip == "*"
    raise ActiveRecord::StaleObjectError.new(record, "update") if header.split(",").map(&:strip).exclude?(etag(record))
  end

  def etag(record) = %("#{record.version}")

  # Runs the block once for each Idempotency-Key, and repeats its response after that.
  def idempotently
    key = request.headers["Idempotency-Key"]
    return yield if key.nil?
    raise Problem.new(400, "invalid_idempotency_key") unless key.match?(/\A[\x21-\x7e]{1,255}\z/)

    fingerprint = Digest::SHA256.hexdigest([ request.path, request.raw_post ].join("\n"))
    ApplicationRecord.transaction do
      claim = IdempotencyKey.claim(user: current_user, key:, fingerprint:)
      if claim.completed?
        response.headers["ETag"] = claim.etag
        render json: claim.body, status: claim.status
      else
        yield
        claim.update!(status: response.status, body: response.body, etag: response.headers["ETag"])
      end
    end
  end

  def render_versioned(record, json, status: :ok)
    response.headers["ETag"] = etag(record)
    render json:, status:
  end

  def render_page(page, &)
    items, next_cursor = page
    render json: { items: items.map(&), next_cursor: }
  end

  def paging
    limit = params[:limit] ? Integer(params[:limit], 10, exception: false) : 50
    raise Problem.new(422, "invalid", errors: [ { field: :limit, code: "invalid" } ]) unless limit&.between?(1, 200)
    { cursor: params[:cursor], limit: }
  end

  def invalid(errors) = problem(422, "invalid", errors:)
  def invalid_field(field) = invalid([ { field:, code: "invalid" } ])
  def problem(...) = render_problem(Problem.new(...))

  def render_problem(problem)
    response.headers.merge!(problem.headers)
    render status: problem.status, content_type: "application/problem+json", json: {
      status: problem.status,
      title: Rack::Utils::HTTP_STATUS_CODES[problem.status],
      code: problem.code,
      errors: problem.errors
    }.compact
  end

  def timestamp(time) = time&.utc&.iso8601(3)

  def user_json(user)
    { id: user.id, email: user.email, name: user.name, time_zone: user.time_zone,
      created_at: timestamp(user.created_at) }
  end

  def member_json(membership)
    { user_id: membership.user_id, name: membership.user.name, email: membership.user.email, role: membership.role }
  end

  def invitation_json(invitation)
    { id: invitation.id, email: invitation.email, role: invitation.role, expires_at: timestamp(invitation.expires_at) }
  end

  def activity_json(activity)
    { id: activity.id, action: activity.action, subject_id: activity.subject_id, fields: activity.fields,
      actor_id: activity.actor_id, actor_name: activity.actor.name, source: activity.source,
      at: timestamp(activity.created_at) }
  end

  def list_json(list)
    { id: list.id, name: list.name, colour: list.colour, role: list.role_of(current_user), version: list.version,
      created_at: timestamp(list.created_at), updated_at: timestamp(list.updated_at) }
  end

  def todo_json(todo)
    { id: todo.id, list_id: todo.list_id, title: todo.title, description: todo.description,
      status: todo.status, priority: todo.priority, due: todo.due, recurrence: todo.recurrence, assignee_id: todo.assignee_id,
      estimate_minutes: todo.estimate_minutes,
      completed_at: timestamp(todo.completed_at), version: todo.version,
      created_at: timestamp(todo.created_at), updated_at: timestamp(todo.updated_at) }
  end
end
