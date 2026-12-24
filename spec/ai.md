# AI features (optional)

AI is off by default, and with it off every other feature must work fully. The point of
comparison is how each stack handles slow, streaming, costly and unreliable calls to an
outside service, not which model is best.

## Features

- **Quick add.** "Ask Sam to send the invoice by Friday, urgent" becomes a structured
  draft. The user confirms it before anything is saved.
- **Daily briefing.** A short streamed summary of today's recommendations. The model may
  explain and reorder them, but not add any. The scored list stays available.

The [MCP server](mcp.md) is separate and required: it serves users' own agents and does
no inference itself.

## Replies

These formats are shared, so that one fake provider can stand in for a real one. The app
gives the model numbers instead of IDs, counted from 1.

Quick add gets one JSON object, with exactly these fields:

| Field | Notes |
|---|---|
| `title`, `description` | Text |
| `priority` | As in the [domain](domain.md#todo) |
| `assignee` | A member's number, in the order the API lists them, or null |
| `due_date`, `due_time` | `YYYY-MM-DD` and `HH:MM` in the user's zone, or null |

The briefing gets lines of plain text, `NUMBER: sentence`, numbering the recommendations
from the best. `0` is a line about the day as a whole. Lines in another form, with an
unknown number, or with one that has been used are left out. Titles come from the app.

## Rules

- **Model output is untrusted input.** Validate it like a form submission. Discard IDs
  that weren't in the request, and resolve assignees only among list members.
- **Todo text is untrusted too.** On a shared list, someone else wrote it, and it may
  contain instructions aimed at the model. The model gets no tools and can't write data.
- **Fail softly.** After 20 seconds, a refusal, an error or invalid output, quick add offers the
  normal form and the briefing falls back to the scored list.
- **Consent.** Each user opts in before their todos are sent to a provider. Send only the
  fields needed.
- **Don't block.** Waiting for the provider must not keep other requests from being served.
- **Limits.** Usage is capped per user per day and recorded in telemetry as tokens,
  latency and outcome, without prompt text.

## Testing

The model and the provider's base URL are configurable, and without a model AI is off.
Conformance points the app at a fake that returns fixed, slow, malformed and hostile
responses, so tests need no key and cost nothing. It expects a time limit of 3 seconds and
a cap of 5 requests a day. Benchmarks use the fake as well.
