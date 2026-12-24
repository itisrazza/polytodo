# CalDAV

The curve-ball. Each list is a calendar collection and each todo is a `VTODO`. Relevant
standards: RFC 4918 (WebDAV), RFC 4791 (CalDAV), RFC 5545 (iCalendar), RFC 6578
(sync), RFC 6764 (discovery).

## Resources

| Path | What |
|---|---|
| `/.well-known/caldav` | Redirects to the DAV root |
| `/dav/` | Root; reports the current principal |
| `/dav/principals/{user}/` | Principal; points to the calendar home |
| `/dav/calendars/{user}/` | Calendar home; one child per readable list |
| `/dav/calendars/{user}/{list}/` | Collection; supports `VTODO` only |
| `/dav/calendars/{user}/{list}/{name}.ics` | One todo |

`{list}` and `{name}` may be anything. Clients must follow discovery rather than rely on these paths; so does conformance.

## Methods

- `OPTIONS`, advertising `calendar-access`
- `PROPFIND` at depth 0 and 1; `infinity` is refused
- `REPORT`: `calendar-query`, `calendar-multiget`, `sync-collection`
- `GET`, `PUT` and `DELETE` on todos

`calendar-query` must support component filters and `time-range` on `VTODO`.
`MKCALENDAR`, `PROPPATCH`, `COPY`, `MOVE`, `LOCK` and scheduling are out of scope. Viewers
see read-only privileges and get `403` on writes.

XML parsing must reject DTDs and external entities.

## Mapping

| Todo | `VTODO` |
|---|---|
| — | `UID`, chosen by whichever side created it, then fixed |
| `title`, `description` | `SUMMARY`, `DESCRIPTION` |
| `status` | `NEEDS-ACTION`, `IN-PROCESS`, `COMPLETED`, `CANCELLED` |
| `completed_at` | `COMPLETED` |
| `priority` | none 0, high 1, medium 5, low 9. Reading: 1–4 high, 5 medium, 6–9 low |
| `due` | `DUE`, as `VALUE=DATE` or with `TZID` and a matching `VTIMEZONE` |
| `assignee_id` | `ATTENDEE` with the member's `mailto:` address |
| `recurrence` | `RRULE` |

## Round-tripping

A client's data must survive a trip through the app:

- The client picks the resource name and `UID` on `PUT`. Both must be kept.
- Properties the app doesn't understand (`X-` properties, `VALARM`, `CATEGORIES`) are
  kept and returned, including after an edit through the UI.
- A `PRIORITY` of 3 stays 3 until the priority is actually changed.
- An `ATTENDEE` who isn't a member is kept, but doesn't set `assignee_id`.

So the original iCalendar data has to be stored next to the parsed fields. A missing
known property clears its field, because `PUT` replaces the whole resource.

- A todo without a `SUMMARY` gets a placeholder title, and text too long for a field is cut
  short in it. Neither changes the stored data.
- `DUE` in UTC has the zone `UTC`. Without a zone, it is taken to be in the user's.
- `TZID` is whatever the client likes. Recognise IANA names, and at least a longer name
  that ends in one.

## Writes

- `If-Match` and `If-None-Match: *` are honoured, with `412` on failure. Neither is
  required here, as not every client sends them.
- A live todo in the same list with the same `UID` under another name is refused with
  the `no-uid-conflict` precondition.
- If the stored data differs from what was sent, don't return an `ETag`, so the client
  knows to refetch.

## Sync

- Every change to a list's todos gets the next number in that list's sequence. A sync
  token encodes a list and a number.
- `sync-collection` with a token returns each todo changed since, once, in its latest
  state. Deleted todos are reported as `404` entries.
- The number must be assigned atomically with the change. If change 8 can become visible
  before change 7, a client syncing in between **loses change 7 permanently**. A plain
  Postgres sequence has this bug, because transactions can commit out of order.

Soft deletion makes this harder. A purged todo leaves nothing to report as deleted, so:

- Each list records `purged_through`, the highest sequence number of any purged tombstone.
- A token below `purged_through` is refused with the `valid-sync-token` precondition,
  which makes the client resync in full.
- Restoring a todo is a change like any other, with a new sequence number.
- A `PUT` to a deleted todo's name creates a new todo. The sync report must then show the
  new one, not the deletion. The old one stays in the trash; restoring it gives it a new
  resource name, or `409` if its `UID` is in use.

## Recurrence

The server stores what clients send and does not advance `due` on their behalf.
Resources with `RECURRENCE-ID` overrides are kept and returned as sent, and the rest of
the app shows only the main component. Rules outside the supported subset are kept too,
and shown read-only.

Completing a recurring todo in the app changes `DUE`, and `DTSTART` if there is one, and
takes the occurrences used off `COUNT`.

**Open question:** RFC 5545 requires `DTSTART` alongside `RRULE`, and `DUE` to be later
than it. Our model has no start, so for now recurring todos made in the app get a `DTSTART`
equal to `DUE`. Conformance doesn't check this. Decide after testing real clients.

## Clients to check by hand

Tasks.org with DAVx⁵, Thunderbird, and Apple Reminders. Record results in `NOTES.md`.

## Hosting

Some CDNs, gateways and serverless platforms block `PROPFIND` and `REPORT`. That is a
finding to record, not a reason to tunnel them through `POST`.
