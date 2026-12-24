# Notes: Rails

What this was like to build. See [the comparison rules](../../README.md#comparing-fairly).

## Built in

- **Optimistic locking.** One line per model, and the UPDATE checks the version, so racing
  writes are safe without extra work.
- **Passwords.** `has_secure_password` covers hashing, the 72-byte limit, and
  `authenticate_by`, which takes as long for unknown accounts as for wrong passwords.
- **CSRF, signed cookies, a content security policy, log filtering, form helpers, and
  front-end navigation** (Turbo), with no JavaScript build step.
- **Time zones,** including skipped and repeated local times.
- **Emails,** with templates, and delivery as a job.
- **File storage** on disk or S3, behind one interface.
- **Changing the clock** for tests, by borrowing Rails' own test helpers.

## Needed a library

- `bcrypt` for password hashing, which Rails expects you to add.
- `tzinfo-data`, so that time zones don't depend on the host.
- `solid_queue` for jobs and schedules. It keeps them in Postgres, so no Redis, and a job is
  saved if and only if the change that needs it is.
- `webauthn` for passkeys, and `jwt` for OpenID Connect.
- `mcp`, `anthropic` and `opentelemetry-*`, all of them official.

## Written by hand

- **CalDAV and iCalendar.** By far the largest part. Rails has nothing for WebDAV, and Puma
  answers its methods with 501 until told otherwise. The parser is ours too, because
  clients' files have to survive being changed, including the parts the app doesn't know.
- **Live updates.** Action Cable's WebSockets weren't used, as the spec asks for server-sent
  events. One thread per process listens to Postgres, and streams take over their sockets, so
  an open page doesn't occupy one of Puma's few threads.
- **OpenID Connect's flow,** around the `jwt` gem's checks.
- **Cursor pagination** (`app/models/keyset.rb`). Rails only has offsets.
- **Limiting failed sign-ins** (`app/models/sign_in_attempt.rb`). Rails' `rate_limit` counts
  every attempt, and depends on the cache store to work across instances.
- **Idempotency keys.** Short, because a unique index and a transaction do the hard part.
- **Strict JSON input.** Rails silently drops unknown parameters and turns `5` into `"5"`,
  while the spec wants both refused.
- **A due value that is a date *or* a local time in a zone.** It takes three columns, plus a
  derived one for sorting.
- **JSON logs.** Rails 8.1's own log lines have addresses, parameters and email recipients in
  them, so `lib/telemetry.rb` writes others.

## Decisions

- **MCP tools call the JSON API in-process,** so permissions, validation and errors are the
  same in both, at the price of encoding everything twice. Each request stands alone, and any
  instance can answer it.
- **AI can't block the app.** Quick add uses at most all but one of a process's web threads,
  and briefings have threads of their own. There is no default model, a refusal is treated as
  any other failure, and nothing is retried.
- **Emails can arrive twice.** Each reminder is queued exactly once, but a worker that dies
  between sending an email and recording it will send it again.
- **Accounts made with OpenID Connect** have no password that works, and can't be unlinked.
- **A passkey's challenge** is kept in the session cookie and lasts five minutes.
- **Health checks leave out storage and email,** so that losing either doesn't take down
  everything else.
- **Telemetry never holds SQL.** Even without values it adds little to the operation's name,
  and there's no longer a question of what it might contain.

## Changing live data

`estimate_minutes` is the [change without downtime](../../spec/persistence.md#migrations). Adding a
column with a constant default doesn't rewrite the table, so one migration is enough, and the
lock timeout keeps it from holding up everyone else. Rails names the columns it
knows when it writes, so the version before it carries on. To check, the previous
commit served requests while the migration ran and the new version started beside it, and both
then read and changed each other's to-dos: 2,200 requests in 20 seconds, none of which failed,
and no estimates lost. Removing a column would take two releases, with `ignored_columns` first.

## Awkward

- An enum value called `none` or `open` clashes with Active Record's own methods, so the
  enums are prefixed: `status_open?`.
- The derived sorting column goes stale if a time zone's future rules change. A real
  deployment would recalculate it after updating `tzinfo-data`.
- `text_field` copies `maxlength` into `size`, which breaks layouts for long fields.
- Attachments are streamed, but leave a lot of garbage behind for a moment: five uploads of
  25 MB at once took a process to about 480 MB, or 315 MB with `MALLOC_ARENA_MAX=2` in place of
  jemalloc.
- `String#delete` is slow with large character ranges, enough to dominate writing XML.
- The `webauthn` gem raises all sorts of errors for malformed input, not only its own.
- The Ruby SDK for metrics is younger than the one for traces, and still below version 1.

## Known gaps

- Search doesn't split text in languages without spaces, such as Japanese.
- A repeating to-do is sent to CalDAV clients with DTSTART equal to DUE, since it has no
  start, while the standard wants DUE to be later. The spec has this as an open question.
