# AI features (optional)

AI is off by default, and with it off every other feature must work fully. The point of
comparison is how each stack handles slow, streaming, costly and unreliable calls to an
outside service, not which model is best.

## Features

- **Quick add.** "Ask Sam to send the invoice by Friday, urgent" becomes a structured
  draft. The user confirms it before anything is saved.
- **Daily briefing.** A short streamed summary of today's recommendations. The model may
  explain and reorder them, but not add any. The scored list stays available.
- **MCP server.** Lets a user's own assistant list, search, create, update and complete
  todos. It uses the same authorization, validation and activity log as the API, and
  needs no model on our side.

## Rules

- **Model output is untrusted input.** Validate it like a form submission. Discard IDs
  that weren't in the request, and resolve assignees only among list members.
- **Todo text is untrusted too.** On a shared list, someone else wrote it, and it may
  contain instructions aimed at the model. The model gets no tools and can't write data.
- **Fail softly.** After 20 seconds, an error or invalid output, quick add offers the
  normal form and the briefing falls back to the scored list.
- **Consent.** Each user opts in before their todos are sent to a provider. Send only the
  fields needed.
- **Limits.** Usage is capped per user per day and recorded in telemetry as tokens,
  latency and outcome, without prompt text.

## Testing

The provider's base URL is configurable. Conformance points it at a fake that returns
fixed, slow, malformed and hostile responses, so tests need no key and cost nothing.
Benchmarks use the fake as well.
