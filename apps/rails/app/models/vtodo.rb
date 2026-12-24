# Translates between to-dos and iCalendar's VTODO, as laid out in spec/caldav.md.
class Vtodo
  STATUSES = { "NEEDS-ACTION" => "open", "IN-PROCESS" => "in_progress", "COMPLETED" => "done",
               "CANCELLED" => "cancelled" }.freeze
  PRIORITIES = { "none" => "0", "high" => "1", "medium" => "5", "low" => "9" }.freeze
  UNTITLED = "Untitled"

  attr_reader :calendar

  class << self
    def parse(text) = new(Ical.parse(text))

    def for(todo)
      return parse(todo.ical) if todo.ical

      calendar = Ical::Component.new("VCALENDAR")
      calendar.set("VERSION", "2.0")
      calendar.set("PRODID", "-//Polytodo//Rails//EN")
      calendar.components << Ical::Component.new("VTODO")
      new(calendar).tap do |vtodo|
        vtodo.main.set("UID", Ical.escape(todo.uid))
        vtodo.main.set("CREATED", Ical.utc(todo.created_at))
        vtodo.write(todo, %w[title description status priority due assignee_id recurrence], at: todo.updated_at)
      end
    end
  end

  def initialize(calendar)
    @calendar = calendar
  end

  def to_s = calendar.to_s

  # The to-do itself, rather than one of its changed occurrences.
  def main
    todos = calendar.children("VTODO")
    todos.find { |todo| todo["RECURRENCE-ID"].nil? } || todos.first
  end

  def uids = calendar.components.reject { |component| component.name == "VTIMEZONE" }.map { |c| c["UID"]&.text }.uniq

  # What the to-do's fields become. Text that's too long for a field is cut short there,
  # but stays whole in the stored calendar data.
  def attributes(list:, user:)
    due = due_for(user)
    {
      title: main["SUMMARY"]&.text.to_s.strip.empty? ? UNTITLED : main["SUMMARY"].text.first(500),
      description: main["DESCRIPTION"]&.text.to_s.first(20_000),
      status:, completed_at: (completed_at if status == "done"),
      priority: priority_from(main["PRIORITY"]&.value.to_i),
      due:, recurrence: main["RRULE"]&.value,
      assignee_id: list.members.where(email: attendees.keys).order(:created_at).pick(:id)
    }
  end

  # Updates only what stands for the given fields, leaving everything else as it was sent.
  def write(todo, fields, at: Time.current, previous_assignee: nil)
    main.set_text("SUMMARY", todo.title) if fields.include?("title")
    main.set_text("DESCRIPTION", todo.description.presence) if fields.include?("description")
    write_status(todo) if fields.include?("status")
    main.set("PRIORITY", (PRIORITIES[todo.priority] unless todo.priority_none?)) if fields.include?("priority")
    write_due(todo) if fields.intersect?(%w[due recurrence])
    write_assignee(todo, previous_assignee) if fields.include?("assignee_id")
    main.set("LAST-MODIFIED", Ical.utc(at))
    main.set("DTSTAMP", Ical.utc(at))
    main.set("SEQUENCE", (main["SEQUENCE"].value.to_i + 1).to_s) if main["SEQUENCE"]
    self
  end

  # The instant a DTSTART, DUE and so on stands for. Dates and times without a zone are
  # taken to be in the user's.
  def instant(property, user) = property && time_value(property, user)&.then { |due| due.date ? due.date.in_time_zone(user.time_zone) : due.sort_at }

  def due_for(user)
    if main["DUE"]
      time_value(main["DUE"], user)
    elsif main["DTSTART"] && main["DURATION"]
      after_duration(time_value(main["DTSTART"], user), main["DURATION"].value)
    end
  end

  private

  def status
    return STATUSES.fetch(main["STATUS"].value.upcase, "open") if main["STATUS"]
    main["COMPLETED"] ? "done" : "open"
  end

  def completed_at
    main["COMPLETED"] && Time.strptime(main["COMPLETED"].value, "%Y%m%dT%H%M%S%z")
  rescue ArgumentError
    nil
  end

  def priority_from(number)
    case number
    when 1..4 then "high"
    when 5 then "medium"
    when 6..9 then "low"
    else "none"
    end
  end

  # { "address" => property }
  def attendees
    main.all("ATTENDEE").to_h { |property| [ property.value.sub(/\Amailto:/i, "").strip.downcase, property ] }
  end

  def time_value(property, user)
    if (match = /\A(\d{4})(\d\d)(\d\d)\z/.match(property.value))
      return Due.new(date: match.captures.join("-"))
    end
    match = /\A(\d{4})(\d\d)(\d\d)T(\d\d)(\d\d)(\d\d)(Z?)\z/.match(property.value) or raise Ical::Invalid, "bad time"
    zone = match[7] == "Z" ? "UTC" : zone_named(property.param("TZID")) || user.time_zone
    Due.new(local: "#{match[1]}-#{match[2]}-#{match[3]}T#{match[4]}:#{match[5]}:#{match[6]}", time_zone: zone)
  rescue Due::Invalid
    raise Ical::Invalid, "bad time"
  end

  # Clients name zones as they like. Most use the IANA name, or something ending in it.
  def zone_named(id)
    return if id.nil?
    definition = calendar.children("VTIMEZONE").find { |zone| zone["TZID"]&.value == id }
    parts = id.split("/")
    names = [ id, definition&.[]("X-LIC-LOCATION")&.value, parts.last(3).join("/"), parts.last(2).join("/") ]
    names.compact.find { |name| Due.zone?(name) } || ActiveSupport::TimeZone::MAPPING[id] || windows_zone(id)
  end

  def windows_zone(id) = ActiveSupport::TimeZone::MAPPING[id.delete_suffix(" Standard Time")]

  def after_duration(start, duration)
    length = ActiveSupport::Duration.parse(duration.delete_prefix("+"))
    return Due.new(date: (start.date + (length.to_i / 1.day.to_i)).iso8601) if start.date
    Due.new(local: (start.local + length.to_i).strftime("%Y-%m-%dT%H:%M:%S"), time_zone: start.time_zone)
  rescue ActiveSupport::Duration::ISO8601Parser::ParsingError
    raise Ical::Invalid, "bad duration"
  end

  def write_status(todo)
    main.set("STATUS", STATUSES.key(todo.status))
    main.set("COMPLETED", todo.completed_at && Ical.utc(todo.completed_at))
    main.set("PERCENT-COMPLETE", todo.status_done? ? "100" : nil) if main["PERCENT-COMPLETE"]
  end

  def write_due(todo)
    due = todo.due
    main.set("DURATION", nil)
    if due
      write_time("DUE", due)
      add_time_zone(due.time_zone, todo) if due.time_zone && due.time_zone != "UTC"
    else
      main.set("DUE", nil)
    end

    rule = todo.recurrence
    rule = todo.rule.from_occurrence(due, anchor: todo.anchor) if todo.rule
    main.set("RRULE", rule)
    # A repeating to-do needs a start. We don't have one, so it's the same as when it's
    # due, which is what Apple's Reminders does. See the open question in the spec.
    if rule && due then write_time("DTSTART", due)
    elsif main["DTSTART"] then main.set("DTSTART", nil)
    end
  end

  def write_time(name, due)
    if due.date then main.set(name, due.date.strftime("%Y%m%d"), { "VALUE" => "DATE" })
    elsif due.time_zone == "UTC" then main.set(name, due.local.strftime("%Y%m%dT%H%M%SZ"))
    else main.set(name, due.local.strftime("%Y%m%dT%H%M%S"), { "TZID" => due.time_zone })
    end
  end

  # Lists the actual changes of offset around the to-do, rather than rules for them.
  def add_time_zone(name, todo)
    return if calendar.children("VTIMEZONE").any? { |zone| zone["TZID"]&.value == name }

    zone = TZInfo::Timezone.get(name)
    from = todo.due.sort_at - 1.year
    to = todo.due.sort_at + (todo.recurrence ? 10.years : 1.year)
    component = Ical::Component.new("VTIMEZONE")
    component.set("TZID", name)
    first = zone.period_for_utc(from)
    component.components << observance(first, first.offset, Time.utc(1970))
    zone.transitions_up_to(to, from).each do |change|
      component.components << observance(change, change.previous_offset, change.at.to_time.utc + change.previous_offset.observed_utc_offset)
    end
    calendar.components.unshift(component)
  end

  def observance(period, previous, local_start)
    offset = period.offset
    Ical::Component.new(offset.dst? ? "DAYLIGHT" : "STANDARD").tap do |component|
      component.set("DTSTART", local_start.strftime("%Y%m%dT%H%M%S"))
      component.set("TZOFFSETFROM", utc_offset(previous.observed_utc_offset))
      component.set("TZOFFSETTO", utc_offset(offset.observed_utc_offset))
      component.set("TZNAME", offset.abbreviation)
    end
  end

  def utc_offset(seconds)
    format("%s%02d%02d", seconds.negative? ? "-" : "+", *(seconds.abs / 60).divmod(60))
  end

  def write_assignee(todo, previous)
    attendees[previous.email]&.then { |property| main.properties.delete(property) } if previous
    return if todo.assignee.nil? || attendees.key?(todo.assignee.email)
    main.properties << Ical::Property.new("ATTENDEE", { "CN" => %("#{todo.assignee.name.gsub(/["\r\n]/, " ")}") },
                                          "mailto:#{todo.assignee.email}")
  end
end
