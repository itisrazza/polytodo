# Something with an address and properties. Subclasses say which properties; each is worked
# out only when asked for.
class Dav::Resource
  include Dav

  attr_reader :user

  def initialize(user) = @user = user

  # { [namespace, name] => -> { children } }. A nil result means there's no such property.
  def properties
    {
      [ DAV, "current-user-principal" ] => -> { [ link(principal_path) ] },
      [ DAV, "principal-collection-set" ] => -> { [ link("/dav/principals/") ] },
      [ DAV, "resourcetype" ] => -> { [ [ DAV, "collection" ] ] }
    }
  end

  def children = []

  # A <response> with the properties asked for, or all of them if names is nil.
  def response(names)
    found, missing = [], []
    (names || properties.keys - expensive).each do |name|
      value = properties[name]&.call
      value ? found << [ *name, *value ] : missing << [ *name ]
    end
    results = [ propstat(found, "200 OK") ]
    results << propstat(missing, "404 Not Found") if names && missing.any?
    [ DAV, "response", [ DAV, "href", href ], *results ]
  end

  def property_names
    [ DAV, "response", [ DAV, "href", href ], propstat(properties.keys, "200 OK") ]
  end

  private

  # Left out unless asked for by name.
  def expensive = [ [ CALDAV, "calendar-data" ] ]

  def propstat(elements, status)
    [ DAV, "propstat", [ DAV, "prop", *elements ], [ DAV, "status", "HTTP/1.1 #{status}" ] ]
  end

  def link(path) = [ DAV, "href", path ]
  def principal_path = "/dav/principals/#{user.id}/"
  def home_path = "/dav/calendars/#{user.id}/"
end
