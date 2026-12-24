# The filter in a calendar-query (RFC 4791, section 9.7).
class Dav::Filter
  # How many occurrences of a repeating to-do to try against a time range.
  OCCURRENCES = 1000

  def initialize(node, user)
    @user = user
    top = elements(node)
    raise unsupported unless top.one? && top.first.name == "comp-filter" && top.first["name"] == "VCALENDAR"
    @conditions = elements(top.first)
  end

  def match?(todo, vtodo) = matches_component?(vtodo.calendar, @conditions, todo, vtodo)

  private

  def unsupported = Dav::Precondition.new(403, Dav::CALDAV, "supported-filter")
  def elements(node) = node.element_children.to_a

  def matches_component?(component, conditions, todo, vtodo)
    conditions.all? do |condition|
      case condition.name
      when "comp-filter" then matches_children?(component, condition, todo, vtodo)
      when "prop-filter" then matches_property?(component, condition)
      when "time-range" then component.name == "VTODO" ? in_range?(component, condition, todo, vtodo) : raise(unsupported)
      else raise unsupported
      end
    end
  end

  def matches_children?(component, condition, todo, vtodo)
    children = component.children(condition["name"].to_s.upcase)
    inner = elements(condition)
    return children.empty? if inner.first&.name == "is-not-defined"
    children.any? { |child| matches_component?(child, inner, todo, vtodo) }
  end

  def matches_property?(component, condition)
    properties = component.all(condition["name"].to_s.upcase)
    inner = elements(condition)
    return properties.empty? if inner.first&.name == "is-not-defined"
    properties.any? do |property|
      inner.all? { |test| test.name == "text-match" ? text_matches?(property.text, test) : raise(unsupported) }
    end
  end

  def text_matches?(text, test)
    found = case test["collation"] || "i;ascii-casemap"
    when "i;ascii-casemap" then text.downcase(:ascii).include?(test.text.downcase(:ascii))
    when "i;octet" then text.include?(test.text)
    else raise Dav::Precondition.new(403, Dav::CALDAV, "supported-collation")
    end
    test["negate-condition"] == "yes" ? !found : found
  end

  # The table for VTODO in section 9.9.
  def in_range?(component, range, todo, vtodo)
    first, last = %w[start end].map { |name| range[name] && time(range[name]) }
    raise unsupported unless first || last
    first ||= Time.utc(1)
    last ||= Time.utc(9999)

    start = vtodo.instant(component["DTSTART"], @user)
    due = component["DUE"] ? vtodo.instant(component["DUE"], @user) : due_from_duration(vtodo, component)
    if (start || due) && component.equal?(vtodo.main) && todo.rule
      return shifts(todo).any? { |shift| overlaps?(start&.+(shift), due&.+(shift), first, last) }
    end
    return overlaps?(start, due, first, last) if start || due

    created, completed = %w[CREATED COMPLETED].map { |name| vtodo.instant(component[name], @user) }
    if created && completed
      (first <= created || first <= completed) && (last >= created || last >= completed)
    elsif completed then first <= completed && last >= completed
    elsif created then last > created
    else true
    end
  end

  def overlaps?(start, due, first, last)
    if start && due then (first < due || first <= start) && (last > start || last >= due)
    elsif start then first <= start && last > start
    else first < due && last >= due
    end
  end

  def due_from_duration(vtodo, component)
    return unless component.equal?(vtodo.main) && component["DURATION"]
    vtodo.due_for(@user)&.then { |due| due.date ? due.date.in_time_zone(@user.time_zone) : due.sort_at }
  end

  # How far each occurrence is from the current one, in seconds.
  def shifts(todo)
    current = todo.due.sort_at
    todo.rule.occurrences(todo.anchor).lazy.map { |occurrence| occurrence.sort_at - current }
        .reject(&:negative?).first(OCCURRENCES)
  end

  def time(text)
    Time.strptime(text, "%Y%m%dT%H%M%S%z")
  rescue ArgumentError
    raise ActionController::BadRequest, "bad time"
  end
end
