# When a to-do is due: a calendar date, or a wall-clock time in a named zone. The zone is
# kept, rather than only an instant, so that changes to daylight saving don't move it.
class Due
  class Invalid < StandardError; end

  attr_reader :date, :local, :time_zone

  def self.zone?(name)
    name.is_a?(String) && TZInfo::Timezone.get(name).present?
  rescue TZInfo::InvalidTimezoneIdentifier
    false
  end

  def self.from_json(value)
    raise Invalid unless value.is_a?(Hash) && value.values.all?(String)

    case value.keys.sort
    when %w[date] then new(date: value["date"])
    when %w[local time_zone] then new(local: value["local"], time_zone: value["time_zone"])
    else raise Invalid
    end
  end

  # date is "2026-03-10"; local is "2026-03-10T20:00:00".
  def initialize(date: nil, local: nil, time_zone: nil)
    if local
      raise Invalid unless self.class.zone?(time_zone)
      @local = parse_local(local)
      @time_zone = time_zone
    else
      @date = parse_date(date)
    end
  end

  # The same time of day on another date.
  def on(day)
    return self.class.new(date: day.iso8601) if date
    self.class.new(local: "#{day.iso8601}T#{local.strftime("%H:%M:%S")}", time_zone:)
  end

  # The value without its zone, and back again.
  def to_s = date ? date.iso8601 : local.strftime("%Y-%m-%dT%H:%M:%S")
  def self.from_s(text, time_zone) = time_zone ? new(local: text, time_zone:) : new(date: text)

  # The instant used to sort and filter. A date counts as the end of that day in UTC, so
  # that the order doesn't depend on who is looking.
  def sort_at = date ? (date + 1).in_time_zone("UTC") : instant

  # The date this falls on, and the moment it passes, for someone in the user's zone.
  def date_for(user) = date || instant.in_time_zone(user.time_zone).to_date
  def deadline_for(user) = date ? (date + 1).in_time_zone(user.time_zone) : instant

  # Identifies the value.
  def key = [ to_s, time_zone ].compact.join(" ")

  def overdue?(user) = date ? date < user.today : instant < Time.current

  def as_json(*)
    date ? { date: date.iso8601 } : { local: to_s, time_zone: }
  end

  def ==(other) = other.is_a?(Due) && as_json == other.as_json

  private

  # Rails moves times skipped by daylight saving forward, and takes the earlier of two.
  def instant
    ActiveSupport::TimeZone[time_zone].local(local.year, local.month, local.day, local.hour, local.min, local.sec).utc
  end

  def parse_date(text)
    raise Invalid unless text.to_s.match?(/\A(?!0000)\d{4}-\d{2}-\d{2}\z/)
    Date.iso8601(text)
  rescue Date::Error
    raise Invalid
  end

  def parse_local(text)
    match = /\A(\d{4}-\d{2}-\d{2})T([01]\d|2[0-3]):([0-5]\d):([0-5]\d)\z/.match(text) or raise Invalid
    date = parse_date(match[1])
    Time.utc(date.year, date.month, date.day, match[2].to_i, match[3].to_i, match[4].to_i)
  end
end
