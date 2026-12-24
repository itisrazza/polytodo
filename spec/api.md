# JSON API

Base path `/api/v1`. An OpenAPI document will become the authoritative description of
request and response shapes; it will be written alongside the first implementation.

## Resources

```text
POST   /sessions                          exchange email and password for a token
DELETE /sessions/current
GET    /me                                PATCH too
GET    /lists                             POST too
GET    /lists/{id}                        PATCH, DELETE too
POST   /lists/{id}/restore
GET    /lists/{id}/members                PATCH, DELETE at /members/{user_id}
POST   /lists/{id}/invitations
POST   /invitations/{token}/accept
GET    /lists/{id}/activity
GET    /lists/{id}/events                 live updates
GET    /lists/{id}/todos                  POST too
GET    /todos/{id}                        PATCH, DELETE too
POST   /todos/{id}/restore
GET    /todos/{id}/attachments            POST too
GET    /attachments/{id}                  DELETE too
GET    /trash
GET    /search?q=
GET    /recommendations/today
```

## Conventions

- **Partial updates** use JSON Merge Patch: an absent field is unchanged, `null` clears.
- **Errors** are `application/problem+json` (RFC 9457). Validation failures are `422`
  with an `errors` array of `{field, code}`. Conformance checks codes, not wording.
- **Pagination** uses opaque cursors: `?limit=` (default 50, maximum 200) and a
  `next_cursor`, null on the last page. No total count, since not every database can
  give one cheaply.
- **Locking**: single lists and todos return an `ETag`. `PATCH` and `DELETE` need
  `If-Match`: missing is `428`, stale is `412`.
- **Idempotency**: `POST`s that create something accept `Idempotency-Key`. Repeating a
  key within 24 hours returns the original result. Reusing it with a different body is
  `422`.

## Listing todos

Filters: `status`, `priority`, `assignee_id`, `due_before`, `due_after`.
Sorts: `created_at` (default), `due`, `priority`. Filters combine with AND, and any
filter can be used with any sort. This is easy in SQL and awkward in DynamoDB, which is
the point.

Search matches whole words, ignoring case, in titles and descriptions across every list
the user can read. Ranking is up to the implementation.

## Live updates

`GET /lists/{id}/events` is a Server-Sent Events stream. The HTML UI may use another
transport if that is more idiomatic.

- Each event has a `type`, the subject's `id` and its new `version`. Clients refetch.
- Events arrive within 2 seconds, including when the write went to another app instance.
- Reconnecting with `Last-Event-ID` replays missed events, or sends `reset` if they are
  no longer available.
- The stream closes within 5 seconds of a user losing access.
