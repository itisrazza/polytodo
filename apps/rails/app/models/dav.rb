# The WebDAV and CalDAV vocabulary, and just enough XML writing for its responses.
module Dav
  DAV = "DAV:"
  CALDAV = "urn:ietf:params:xml:ns:caldav"
  CALENDAR_SERVER = "http://calendarserver.org/ns/"
  APPLE = "http://apple.com/ns/ical/"
  PREFIXES = { DAV => "d", CALDAV => "c", CALENDAR_SERVER => "cs", APPLE => "a" }.freeze

  # Characters that XML can't hold, even escaped.
  NOT_XML = /[^\t\n\r\u0020-\uD7FF\uE000-\uFFFD\u{10000}-\u{10FFFF}]/

  # A request that breaks one of the conditions named in the RFCs.
  class Precondition < StandardError
    attr_reader :status, :element

    def initialize(status, namespace, name)
      @status = status
      @element = [ namespace, name ]
      super(name)
    end
  end

  class << self
    # Elements are arrays: [namespace, name, *children]. Children are elements, text, or a
    # hash of attributes.
    def document(element)
      %(<?xml version="1.0" encoding="utf-8"?>\n#{write(element, root: true)})
    end

    def parse(text)
      document = Nokogiri::XML(text) { |config| config.strict.nonet }
      # Document types are the way in for entity expansion and external files.
      raise ActionController::BadRequest, "document type" if document.internal_subset
      document.root or raise ActionController::BadRequest, "empty document"
    rescue Nokogiri::XML::SyntaxError
      raise ActionController::BadRequest, "malformed XML"
    end

    def name_of(node) = [ node.namespace&.href.to_s, node.name ]

    private

    def write(element, root: false)
      return ERB::Util.html_escape(element.gsub(NOT_XML, "")).to_s if element.is_a?(String)

      namespace, name, *children = element
      prefix = PREFIXES[namespace]
      tag = prefix ? "#{prefix}:#{name}" : name
      attributes = root ? PREFIXES.map { |uri, short| %( xmlns:#{short}="#{uri}") }.join : ""
      children, given = children.partition { |child| !child.is_a?(Hash) }
      attributes += given.reduce({}, :merge).map { |key, value| %( #{key}="#{ERB::Util.html_escape(value)}") }.join
      attributes += %( xmlns="#{ERB::Util.html_escape(namespace)}") unless prefix
      return "<#{tag}#{attributes}/>" if children.empty?
      "<#{tag}#{attributes}>#{children.map { |child| write(child) }.join}</#{tag}>"
    end
  end
end
