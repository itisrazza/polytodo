# The subset of iCalendar's RRULE described in spec/domain.md. It works on calendar dates:
# every occurrence has the anchor's time of day.
class Recurrence
  class Invalid < StandardError; end

  WEEKDAYS = %w[SU MO TU WE TH FR SA].freeze
  FREQUENCIES = %w[DAILY WEEKLY MONTHLY YEARLY].freeze
  PARTS = %w[FREQ INTERVAL BYDAY BYMONTHDAY COUNT UNTIL].freeze
  # Rules can be written that never match, such as the 30th of every twelfth month from
  # February. Give up looking after this long.
  HORIZON = 100 # years

  attr_reader :text

  def self.parse(text) = new(text)

  def self.supported?(text)
    parse(text)
    true
  rescue Invalid
    false
  end

  def initialize(text)
    @text = text
    pairs = text.split(";", -1).map { |part| part.split("=", 2) }
    raise Invalid unless pairs.all? { |pair| pair.size == 2 }
    parts = pairs.to_h
    raise Invalid if parts.size != pairs.size || (parts.keys - PARTS).any?

    @frequency = parts["FREQ"]
    raise Invalid unless FREQUENCIES.include?(@frequency)
    @interval = parts["INTERVAL"] ? number(parts["INTERVAL"], 1..9999) : 1
    @count = parts["COUNT"] && number(parts["COUNT"], 1..9999)
    @month_days = parts["BYMONTHDAY"]&.split(",", -1)&.map { |day| signed(day, 1..31) }
    @weekdays = parts["BYDAY"]&.split(",", -1)&.map { |day| parse_weekday(day) }
    @until = parts["UNTIL"]&.then { |value| parse_until(value) }
    raise Invalid if @count && @until
    raise Invalid if @frequency == "WEEKLY" && @month_days
  end

  # Whether the rule can be used with this due value: UNTIL has to be the same kind.
  def suits?(due) = @until.nil? || @until.is_a?(Date) == !due.date.nil?

  # The first occurrence after the given one for which the block is true, or nil.
  def next_after(due, anchor:)
    occurrences(anchor, from: (day_of(due) unless @count)).each do |occurrence|
      return occurrence if day_of(occurrence) > day_of(due) && yield(occurrence)
    end
    nil
  end

  # Due values in order, starting with the anchor if it matches the rule. Skips ahead to
  # near "from" if given, which doesn't work with COUNT.
  def occurrences(anchor, from: nil)
    Enumerator.new do |found|
      start = day_of(anchor)
      number = 0
      index = from ? [ periods_between(start, from) - 1, 0 ].max : 0
      last_year = [ start, from ].compact.max.year + HORIZON
      loop do
        first = period(start, index)
        break if first.year > last_year || first.year > 9999
        days_in(first, start).each do |day|
          next if day < start
          occurrence = anchor.on(day)
          raise StopIteration if (@until && past_until?(occurrence)) || (@count && number >= @count)
          number += 1
          found << occurrence
        end
        index += 1
      end
    end
  end

  # The rule as seen from a later occurrence, with those already used taken off COUNT.
  def from_occurrence(due, anchor:)
    return text unless @count
    used = occurrences(anchor).take_while { |occurrence| day_of(occurrence) < day_of(due) }.size
    text.sub(/COUNT=\d+/, "COUNT=#{[ @count - used, 1 ].max}")
  end

  private

  def number(value, range)
    raise Invalid unless value.match?(/\A\d{1,4}\z/) && range.cover?(value.to_i)
    value.to_i
  end

  def signed(value, range)
    match = /\A([+-]?)(\d{1,2})\z/.match(value) or raise Invalid
    number = number(match[2], range)
    match[1] == "-" ? -number : number
  end

  # Returns [ordinal or nil, weekday number].
  def parse_weekday(value)
    match = /\A([+-]?\d{1,2})?(SU|MO|TU|WE|TH|FR|SA)\z/.match(value) or raise Invalid
    raise Invalid if match[1] && %w[DAILY WEEKLY].include?(@frequency)
    [ match[1] && signed(match[1], @frequency == "MONTHLY" ? 1..5 : 1..53), WEEKDAYS.index(match[2]) ]
  end

  def parse_until(value)
    case value
    when /\A\d{8}\z/ then Date.strptime(value, "%Y%m%d")
    when /\A\d{8}T\d{6}Z\z/ then Time.strptime(value, "%Y%m%dT%H%M%S%z")
    else raise Invalid
    end
  rescue ArgumentError
    raise Invalid
  end

  def past_until?(occurrence)
    @until.is_a?(Date) ? occurrence.date > @until : occurrence.sort_at > @until
  end

  def day_of(due) = due.date || due.local.to_date

  # The first day of the period with this index, counting from the anchor's.
  def period(start, index)
    steps = index * @interval
    case @frequency
    when "DAILY" then start + steps
    when "WEEKLY" then start.beginning_of_week + (7 * steps)
    when "MONTHLY" then start.beginning_of_month >> steps
    when "YEARLY" then start.beginning_of_year >> (12 * steps)
    end
  end

  def periods_between(start, day)
    periods = case @frequency
    when "DAILY" then (day - start).to_i
    when "WEEKLY" then (day - start).to_i / 7
    when "MONTHLY" then ((day.year - start.year) * 12) + day.month - start.month
    when "YEARLY" then day.year - start.year
    end
    periods / @interval
  end

  def days_in(first, start)
    case @frequency
    when "DAILY" then [ first ].select { |day| on_month_day?(day) && on_weekday?(day, nil) }
    when "WEEKLY"
      weekdays = @weekdays ? @weekdays.map(&:last) : [ start.wday ]
      (first..first + 6).select { |day| weekdays.include?(day.wday) }
    when "MONTHLY" then matching(first..first.end_of_month) { [ same_day(first.year, first.month, start.day) ] }
    when "YEARLY" then matching(first..first.end_of_year) { [ same_day(first.year, start.month, start.day) ] }
    end
  end

  def matching(range)
    return yield.compact unless @month_days || @weekdays
    range.select { |day| on_month_day?(day) && on_weekday?(day, range) }
  end

  def same_day(year, month, day) = (Date.new(year, month, day) if Date.valid_date?(year, month, day))

  def on_month_day?(day)
    @month_days.nil? || @month_days.include?(day.day) || @month_days.include?(day.day - day.end_of_month.day - 1)
  end

  # An ordinal counts within the month or year: -1FR is its last Friday.
  def on_weekday?(day, range)
    return true if @weekdays.nil?
    @weekdays.any? do |ordinal, weekday|
      next false unless day.wday == weekday
      next true unless ordinal
      ordinal.positive? ? (day - range.first).to_i / 7 == ordinal - 1 : (range.last - day).to_i / 7 == -ordinal - 1
    end
  end
end
