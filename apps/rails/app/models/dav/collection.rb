# A list, as a calendar that holds only VTODOs.
class Dav::Collection < Dav::Resource
  REPORTS = [ [ Dav::CALDAV, "calendar-query" ], [ Dav::CALDAV, "calendar-multiget" ],
              [ Dav::DAV, "sync-collection" ] ].freeze
  MAX_SIZE = 1.megabyte

  attr_reader :list

  def initialize(user, list)
    super(user)
    @list = list
  end

  def href = "#{home_path}#{list.id}/"
  def path_to(name) = "#{href}#{ERB::Util.url_encode(name)}"

  def properties
    super.merge(
      [ DAV, "resourcetype" ] => -> { [ [ DAV, "collection" ], [ CALDAV, "calendar" ] ] },
      [ DAV, "displayname" ] => -> { [ list.name ] },
      [ DAV, "owner" ] => -> { [ link("/dav/principals/#{list.memberships.find(&:owner?).user_id}/") ] },
      [ DAV, "sync-token" ] => -> { [ sync_token ] },
      [ DAV, "current-user-privilege-set" ] => -> { privileges.map { |name| [ DAV, "privilege", [ DAV, name ] ] } },
      [ DAV, "supported-report-set" ] => -> {
        REPORTS.map { |name| [ DAV, "supported-report", [ DAV, "report", name ] ] }
      },
      [ CALDAV, "supported-calendar-component-set" ] => -> { [ [ CALDAV, "comp", { name: "VTODO" } ] ] },
      [ CALDAV, "max-resource-size" ] => -> { [ MAX_SIZE.to_s ] },
      [ CALENDAR_SERVER, "getctag" ] => -> { [ sync_token ] },
      [ APPLE, "calendar-color" ] => -> { [ list.colour ] }
    )
  end

  def children = todos.order(:created_at, :id).map { |todo| object(todo) }
  def todos = list.todos.live.preload(:assignee)
  def object(todo) = Dav::Object.new(user, self, todo)

  def sync_token(number = list.change_seq) = "urn:polytodo:sync:#{list.id}:#{number}"

  # The change number in a token, if it can still be used.
  def number_from(token)
    number = Integer(token.delete_prefix("urn:polytodo:sync:#{list.id}:"), 10, exception: false)
    return number if number&.between?(list.purged_through, list.change_seq)
    raise Dav::Precondition.new(403, DAV, "valid-sync-token")
  end

  private

  def privileges
    writing = %w[write write-content bind unbind] if list.allows?(user, :edit)
    [ "read", "read-current-user-privilege-set", *writing ]
  end
end
