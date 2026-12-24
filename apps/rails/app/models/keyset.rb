# Cursor pagination: rather than skipping an offset, each page starts after the last row of
# the one before, so rows are neither repeated nor missed when others are added.
class Keyset
  class InvalidCursor < StandardError; end

  attr_reader :name

  # expression and type are SQL, and must never come from a request.
  def initialize(name, expression, type:, descending: false)
    @name = name
    @expression = expression
    @type = type
    @descending = descending
  end

  # Returns up to limit records and the cursor for the next page.
  def page(scope, cursor:, limit:)
    pages([ scope ], cursor:, limit:)
  end

  # As page, but over several tables that share the sort expression.
  def pages(scopes, cursor:, limit:)
    position = decode(cursor) if cursor
    rows = scopes.flat_map { |scope| rows(scope, position, limit + 1) }
    if scopes.many?
      rows.sort_by! { |row| [ row.keyset_value, row.id ] }
      rows.reverse! if @descending
    end
    page = rows.first(limit)
    [ page, (encode(page.last) if rows.size > limit) ]
  end

  private

  def rows(scope, position, count)
    id = "#{scope.klass.quoted_table_name}.id"
    if position
      comparison = @descending ? "<" : ">"
      scope = scope.where("(#{@expression}, #{id}) #{comparison} (?::#{@type}, ?::uuid)", *position)
    end
    direction = @descending ? "DESC" : "ASC"
    scope.select("#{scope.klass.quoted_table_name}.*", "(#{@expression})::text AS keyset_value")
         .order(Arel.sql("#{@expression} #{direction}, #{id} #{direction}")).limit(count).to_a
  end

  # Signed, so a cursor that verifies is known to hold values Postgres accepts.
  def encode(row) = verifier.generate([ row.keyset_value, row.id ], purpose: @name)

  def decode(cursor)
    raise InvalidCursor unless cursor.is_a?(String)
    verifier.verify(cursor, purpose: @name)
  rescue ActiveSupport::MessageVerifier::InvalidSignature
    raise InvalidCursor
  end

  def verifier
    @@verifier ||= ActiveSupport::MessageVerifier.new(
      Rails.application.key_generator.generate_key("keyset cursor"), url_safe: true, serializer: JSON
    )
  end
end
