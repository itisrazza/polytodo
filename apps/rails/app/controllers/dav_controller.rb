# WebDAV and CalDAV (RFC 4918, 4791 and 6578). The models in app/models/dav know what each
# address has; this deals with the methods.
class DavController < ActionController::API
  METHODS = "OPTIONS, GET, HEAD, PUT, DELETE, PROPFIND, REPORT"

  before_action { response.headers["DAV"] = "1, 3, calendar-access" }
  before_action :authenticate, except: :options

  rescue_from(ActiveRecord::RecordNotFound) { head :not_found }
  rescue_from(Forbidden) { refuse Dav::Precondition.new(403, Dav::DAV, "need-privileges") }
  rescue_from(Dav::Precondition) { |error| refuse error }
  rescue_from(ActionController::BadRequest) { head :bad_request }

  def options
    response.headers["Allow"] = METHODS
    head :ok
  end

  def not_allowed
    response.headers["Allow"] = METHODS
    head :method_not_allowed
  end

  # An address made of nothing we know.
  def missing = head(:not_found)

  def propfind
    depth = request.headers["Depth"]
    raise Dav::Precondition.new(403, Dav::DAV, "propfind-finite-depth") unless %w[0 1].include?(depth)

    query = request.raw_post.present? ? Dav.parse(request.raw_post) : nil
    raise ActionController::BadRequest if query && Dav.name_of(query) != [ Dav::DAV, "propfind" ]
    resources = depth == "1" ? [ resource, *resource.children ] : [ resource ]
    if query&.element_children&.any? { |child| child.name == "propname" }
      multistatus resources.map(&:property_names)
    else
      names = names_in(query)
      multistatus(resources.map { |found| found.response(names) })
    end
  end

  def report
    query = Dav.parse(request.raw_post)
    raise ActiveRecord::RecordNotFound unless resource.is_a?(Dav::Collection)
    case Dav.name_of(query)
    when [ Dav::CALDAV, "calendar-query" ] then calendar_query(query)
    when [ Dav::CALDAV, "calendar-multiget" ] then multiget(query)
    when [ Dav::DAV, "sync-collection" ] then sync_collection(query)
    else raise Dav::Precondition.new(403, Dav::DAV, "supported-report")
    end
  end

  def get
    return not_allowed unless resource.is_a?(Dav::Object)
    response.headers["ETag"] = resource.etag
    response.headers["Last-Modified"] = resource.todo.updated_at.httpdate
    render plain: resource.data, content_type: Dav::Object::CONTENT_TYPE
  end

  def put
    list = current_user.list!(params[:list_id], :edit)
    vtodo, text = calendar_from_body

    list.with_lock do
      todo = list.todos.live.find_by(resource_name: name)
      check_conditions(todo)
      check_uid(list, vtodo.uids, todo)

      todo ||= list.todos.build(resource_name: name, uid: vtodo.uids.first)
      created = todo.new_record?
      todo.assign_attributes(ical: text, **vtodo.attributes(list:, user: current_user))
      todo.save!
      # What we store is exactly what was sent, so the client may keep its copy.
      response.headers["ETag"] = Dav::Object.new(current_user, nil, todo).etag
      head created ? :created : :no_content
    end
  rescue Ical::Invalid
    raise Dav::Precondition.new(403, Dav::CALDAV, "valid-calendar-data")
  end

  def delete
    return not_allowed unless name
    list = current_user.list!(params[:list_id], :edit)
    list.with_lock do
      todo = list.todos.live.find_by!(resource_name: name)
      check_conditions(todo)
      todo.soft_delete!
    end
    head :no_content
  end

  private

  attr_reader :current_user

  def authenticate
    ActionController::HttpAuthentication::Basic.authenticate(request) do |email, secret|
      @current_user = AppPassword.authenticate(email, secret)&.user if [ email, secret ].none? { |text| text.include?("\0") }
    end
    if @current_user
      Current.user = @current_user
      Current.source = "caldav"
    else
      response.headers["WWW-Authenticate"] = 'Basic realm="Polytodo", charset="UTF-8"'
      head :unauthorized
    end
  end

  def name = params[:name]&.then { |given| given.valid_encoding? && given.exclude?("\0") ? given : raise(ActiveRecord::RecordNotFound) }

  # Everything is under the user's own ID; other people's addresses don't exist.
  def resource
    @resource ||= begin
      raise ActiveRecord::RecordNotFound if params[:user_id] && params[:user_id] != current_user.id
      if params[:list_id]
        collection = Dav::Collection.new(current_user, current_user.list!(params[:list_id]))
        name ? collection.object(collection.todos.find_by!(resource_name: name)) : collection
      else
        { "root" => Dav::Root, "principal" => Dav::Principal, "home" => Dav::Home }.fetch(params[:kind]).new(current_user)
      end
    end
  end

  # Nil means all of them.
  def names_in(query)
    query&.element_children&.find { |child| Dav.name_of(child) == [ Dav::DAV, "prop" ] }&.element_children
         &.map { |child| Dav.name_of(child) }
  end

  def calendar_query(query)
    filter = child(query, Dav::CALDAV, "filter") or raise ActionController::BadRequest
    filter = Dav::Filter.new(filter, current_user)
    found = resource.children.select { |object| filter.match?(object.todo, object.vtodo) }
    names = names_in(query)
    multistatus(found.map { |object| object.response(names) })
  end

  def multiget(query)
    hrefs = query.element_children.select { |node| Dav.name_of(node) == [ Dav::DAV, "href" ] }.map { |node| node.text.strip }
    wanted = hrefs.index_with { |href| URI.decode_uri_component(URI(href).path.delete_prefix(resource.href)) rescue nil }
    found = resource.todos.where(resource_name: wanted.values.compact.reject { |text| text.include?("\0") }).index_by(&:resource_name)
    names = names_in(query)
    multistatus(wanted.map { |href, wanted_name| found[wanted_name] ? resource.object(found[wanted_name]).response(names) : gone(href) })
  end

  def sync_collection(query)
    list = resource.list
    token = child(query, Dav::DAV, "sync-token")&.text.to_s.strip
    limit = child(query, Dav::DAV, "limit")&.at_xpath(".//*[local-name()='nresults']")&.text.to_i
    limit = 1000 unless limit.between?(1, 1000)

    # Changes numbered after this, even if one arrives while we're reading, are for next time.
    todos = list.todos.where(change_seq: ..list.change_seq)
    todos = token.empty? ? todos.live : todos.where(change_seq: (resource.number_from(token) + 1)..)
    changed = todos.preload(:assignee).order(:change_seq).limit(limit + 1).to_a
    more = changed.size > limit
    changed = changed.first(limit)

    # A name can belong to a deleted to-do and to a newer one that replaced it.
    replaced = list.todos.live.where(resource_name: changed.select(&:deleted_at).map(&:resource_name)).pluck(:resource_name).to_set
    names = names_in(query)
    responses = changed.filter_map do |todo|
      next resource.object(todo).response(names) unless todo.deleted_at
      gone(resource.path_to(todo.resource_name)) unless replaced.include?(todo.resource_name)
    end
    responses << [ Dav::DAV, "response", [ Dav::DAV, "href", resource.href ], status("507 Insufficient Storage"),
                   [ Dav::DAV, "error", [ Dav::DAV, "number-of-matches-within-limits" ] ] ] if more
    multistatus(responses, [ Dav::DAV, "sync-token", more ? resource.sync_token(changed.last.change_seq) : resource.sync_token ])
  end

  def child(node, namespace, name) = node.element_children.find { |found| Dav.name_of(found) == [ namespace, name ] }
  def gone(href) = [ Dav::DAV, "response", [ Dav::DAV, "href", href ], status("404 Not Found") ]
  def status(text) = [ Dav::DAV, "status", "HTTP/1.1 #{text}" ]

  def calendar_from_body
    raise Dav::Precondition.new(403, Dav::CALDAV, "max-resource-size") if request.content_length.to_i > Dav::Collection::MAX_SIZE
    raise Dav::Precondition.new(403, Dav::CALDAV, "supported-calendar-data") unless request.media_type.in?([ "text/calendar", nil ])
    text = request.raw_post.dup.force_encoding(Encoding::UTF_8)
    raise Ical::Invalid if !text.valid_encoding? || text.include?("\0")

    vtodo = Vtodo.parse(text)
    kinds = vtodo.calendar.components.map(&:name) - [ "VTIMEZONE" ]
    raise Dav::Precondition.new(403, Dav::CALDAV, "supported-calendar-component") unless kinds.uniq == [ "VTODO" ]
    uid = vtodo.uids
    if vtodo.calendar["METHOD"] || !uid.one? || uid.first.blank? || uid.first.length > 1000
      raise Dav::Precondition.new(403, Dav::CALDAV, "valid-calendar-object-resource")
    end
    [ vtodo, text ]
  end

  def check_conditions(todo)
    current = Dav::Object.new(current_user, nil, todo).etag if todo
    if (wanted = request.headers["If-Match"])
      raise Dav::Precondition.new(412, Dav::DAV, "if-match") unless current && matches?(wanted, current)
    end
    if (unwanted = request.headers["If-None-Match"])
      raise Dav::Precondition.new(412, Dav::DAV, "if-none-match") if current && matches?(unwanted, current)
    end
  end

  def matches?(header, etag) = header.strip == "*" || header.split(",").map(&:strip).include?(etag)

  def check_uid(list, uids, todo)
    changed = todo && todo.uid != uids.first
    taken = list.todos.live.where(uid: uids.first).where.not(id: todo&.id).exists?
    raise Dav::Precondition.new(403, Dav::CALDAV, "no-uid-conflict") if changed || taken
  end

  def multistatus(responses, *more)
    render_xml [ Dav::DAV, "multistatus", *responses, *more ], 207
  end

  def refuse(error) = render_xml([ Dav::DAV, "error", error.element ], error.status)

  def render_xml(element, status)
    render body: Dav.document(element), content_type: "application/xml; charset=utf-8", status:
  end
end
