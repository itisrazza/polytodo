# Notes: Rails

What tier 1 was like to build. See [the comparison rules](../../README.md#comparing-fairly).

## Built in

- **Optimistic locking.** One line per model, and the UPDATE checks the version, so racing
  writes are safe without extra work.
- **Passwords.** `has_secure_password` covers hashing, the 72-byte limit, and
  `authenticate_by`, which takes as long for unknown accounts as for wrong passwords.
- **CSRF, signed cookies, a content security policy, log filtering, form helpers, and
  front-end navigation** (Turbo), with no JavaScript build step.
- **Time zones,** including skipped and repeated local times.
- **Changing the clock** for tests, by borrowing Rails' own test helpers.

## Needed a library

- `bcrypt` for password hashing, which Rails expects you to add.
- `tzinfo-data`, so that time zones don't depend on the host.

## Written by hand

- **Cursor pagination** (`app/models/keyset.rb`). Rails only has offsets.
- **Limiting failed sign-ins** (`app/models/sign_in_attempt.rb`). Rails' `rate_limit` counts
  every attempt, and depends on the cache store to work across instances.
- **Idempotency keys.** Short, because a unique index and a transaction do the hard part.
- **Strict JSON input.** Rails silently drops unknown parameters and turns `5` into `"5"`,
  while the spec wants both refused.
- **A due value that is a date *or* a local time in a zone.** It takes three columns, plus a
  derived one for sorting.

## Awkward

- An enum value called `none` or `open` clashes with Active Record's own methods, so the
  enums are prefixed: `status_open?`.
- The derived sorting column goes stale if a time zone's future rules change. A real
  deployment would recalculate it after updating `tzinfo-data`.
- `text_field` copies `maxlength` into `size`, which breaks layouts for long fields.

## Not done yet

- Solid Queue, Solid Cable and Solid Cache were left out, and will be added by the tiers
  that need them. Telemetry is also still to come.
- Nothing purges old sessions, idempotency keys or deleted items until the tier 4 sweeper.
  They are ignored once expired.
