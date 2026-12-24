# The API parses its own request bodies (see Api::V1::BaseController): it accepts merge
# patches, needs the original JSON types, and must keep to-do text out of the logs.
ActionDispatch::Request.parameter_parsers = {}
