# Reading and writing iCalendar (RFC 5545). Everything a client sends is kept, including
# properties we don't understand, so lines are only rewritten when their value changes.
module Ical
  class Invalid < StandardError; end

  Property = Struct.new(:name, :params, :value) do
    # NAME;PARAM=VALUE;PARAM="QUOTED":VALUE
    LINE = /\A([A-Za-z0-9-]+)((?:;[A-Za-z0-9-]+=(?:"[^"]*"|[^";:,]*)(?:,(?:"[^"]*"|[^";:,]*))*)*):(.*)\z/m
    PARAM = /;([A-Za-z0-9-]+)=((?:"[^"]*"|[^";:,]*)(?:,(?:"[^"]*"|[^";:,]*))*)/

    def self.parse(line)
      match = LINE.match(line) or raise Invalid, "unreadable line"
      new(match[1].upcase, match[2].scan(PARAM).to_h { |name, value| [ name.upcase, value ] }, match[3])
    end

    def param(name) = params[name]&.delete_prefix('"')&.delete_suffix('"')

    def text = value.gsub(/\\([\\;,nN])/) { $1.casecmp?("n") ? "\n" : $1 }

    def to_s = "#{name}#{params.map { |key, value| ";#{key}=#{value}" }.join}:#{value}"
  end

  class Component
    attr_reader :name, :properties, :components

    def initialize(name)
      @name = name
      @properties = []
      @components = []
    end

    def [](name) = properties.find { |property| property.name == name }
    def all(name) = properties.select { |property| property.name == name }
    def children(name) = components.select { |component| component.name == name }

    # Replaces the first property with this name, or adds one. A nil value removes it.
    def set(name, value, params = {})
      return properties.reject! { |property| property.name == name } if value.nil?
      if (existing = self[name])
        existing.value = value
        existing.params = params
      else
        properties << Property.new(name, params, value)
      end
    end

    def set_text(name, text) = set(name, text && Ical.escape(text))

    def to_s = lines.map { |line| "#{Ical.fold(line)}\r\n" }.join

    def lines = [ "BEGIN:#{name}", *properties.map(&:to_s), *components.flat_map(&:lines), "END:#{name}" ]
  end

  class << self
    # Returns the VCALENDAR.
    def parse(text)
      root = Component.new(nil)
      stack = [ root ]
      text.gsub(/\r?\n[ \t]/, "").split(/\r?\n/).each do |line|
        next if line.empty?
        property = Property.parse(line)
        case property.name
        when "BEGIN"
          component = Component.new(property.value.strip.upcase)
          stack.last.components << component
          stack << component
          raise Invalid, "nested too deeply" if stack.size > 10
        when "END"
          raise Invalid, "unbalanced" unless stack.size > 1 && stack.pop.name == property.value.strip.upcase
        else
          raise Invalid, "outside a component" if stack.one?
          stack.last.properties << property
        end
      end
      raise Invalid, "unbalanced" unless stack.one?
      calendar = root.components.first
      raise Invalid, "not one calendar" unless root.components.one? && calendar.name == "VCALENDAR"
      calendar
    end

    def escape(text) = text.gsub(/[\\;,]/) { |char| "\\#{char}" }.gsub(/\r\n|\r|\n/, "\\n")

    # Lines hold at most 75 bytes, and are continued without splitting a character.
    def fold(line)
      return line if line.bytesize <= 75
      folded = +""
      size = 0
      line.each_char do |char|
        if size + char.bytesize > 75
          folded << "\r\n "
          size = 1
        end
        folded << char
        size += char.bytesize
      end
      folded
    end

    def utc(time) = time.utc.strftime("%Y%m%dT%H%M%SZ")
  end
end
