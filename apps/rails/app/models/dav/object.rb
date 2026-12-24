# A to-do, as a calendar object.
class Dav::Object < Dav::Resource
  CONTENT_TYPE = "text/calendar; charset=utf-8; component=VTODO"

  attr_reader :todo

  def initialize(user, collection, todo)
    super(user)
    @collection = collection
    @todo = todo
  end

  def href = @collection.path_to(todo.resource_name)
  # Includes the ID because a name can be used again after its to-do is deleted.
  def etag = %("#{todo.id}-#{todo.version}")
  def vtodo = @vtodo ||= Vtodo.for(todo)
  def data = todo.ical || vtodo.to_s

  def properties
    super.merge(
      [ DAV, "resourcetype" ] => -> { [] },
      [ DAV, "getetag" ] => -> { [ etag ] },
      [ DAV, "getcontenttype" ] => -> { [ CONTENT_TYPE ] },
      [ DAV, "getcontentlength" ] => -> { [ data.bytesize.to_s ] },
      [ DAV, "getlastmodified" ] => -> { [ todo.updated_at.httpdate ] },
      [ CALDAV, "calendar-data" ] => -> { [ data ] }
    )
  end
end
