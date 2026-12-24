# JSON API

Base path `/api/v1`. [`openapi.yaml`](openapi.yaml) is the authoritative description of
request and response shapes. It covers every tier; each part names its tier where that matters.
Conformance checks every response against it.

## Resources

```text
POST   /users                             create an account
POST   /sessions                          exchange email and password for a token
DELETE /sessions/current
GET    /me                                PATCH too
GET    /me/app-passwords                  POST too; DELETE at /me/app-passwords/{id}
GET    /lists                             POST too
GET    /lists/{id}                        PATCH, DELETE too
POST   /lists/{id}/restore
GET    /lists/{id}/members                PATCH, DELETE at /members/{user_id}
GET    /lists/{id}/invitations            POST too; DELETE at /invitations/{invitation_id}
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
  `null` for a field that must have a value is `required`.
- **Unknown fields** in a body are refused, so a client notices a typo or a feature from a
  tier the app doesn't have.
- **Text** is measured in Unicode code points, not bytes or UTF-16 units. Text made only
  of white space counts as empty. Text containing U+0000 is `invalid`.
- **Errors** are `application/problem+json` (RFC 9457). Validation failures are `422`
  with an `errors` array of `{field, code}`. Conformance checks codes, not wording. Field
  codes are `required`, `invalid`, `too_short`, `too_long`, `taken` and `unknown_field`.
  A body that isn't a JSON object is `400`.
- **Pagination** uses opaque cursors: `?limit=` (default 50, maximum 200) and a
  `next_cursor`, null on the last page. Items are under `items`. No total count, since
  not every database can give one cheaply. Items that don't change while a client pages
  through are returned exactly once, whatever else is added.
- **Locking**: single lists and todos return an `ETag`, which is their `version` in
  quotes. `PATCH` and `DELETE` need
  `If-Match`: missing is `428`, stale is `412`. Of several writes racing on one version,
  exactly one succeeds. Restoring needs no version, and restoring something that isn't
  deleted returns it unchanged.
- **Idempotency**: signed-in `POST`s that create something accept `Idempotency-Key`. Repeating a
  key within 24 hours returns the original result, even if the first request is still
  running. Reusing it with a different body is `422`. Failed requests aren't remembered.

## Listing todos

Filters: `status`, `priority`, `assignee_id`, `due_before`, `due_after`.
Sorts: `created_at` (default), `due`, `priority`, with a leading `-` for descending.
Filters combine with AND, and any filter can be used with any sort. This is easy in SQL
and awkward in DynamoDB, which is the point.

- `due_after` is inclusive and `due_before` exclusive. Both are instants.
- For sorting and filtering, a date-only `due` counts as the end of that day *in UTC*, so
  the order doesn't depend on who is looking and can be indexed.
- `assignee_id=none` finds unassigned todos.
- Todos without a due date come last whichever way `due` is sorted, and don't match
  either due filter.
- Priority ascends from `none` to `high`. Ties are broken consistently.

## Trash

`GET /trash` lists deleted lists and todos together, most recently deleted first. A
deleted list stands for its todos, which aren't shown separately. It shows only what the
user may restore: lists they own, and todos where they can edit.

Search matches whole words, ignoring case, in titles and descriptions across every list
the user can read, and returns todos that have all of them. Punctuation separates words.
Ranking is up to the implementation.

A file is uploaded as `multipart/form-data` in a field named `file`. One over the limit
gets `413`, and an eleventh gets `409`.

## Live updates

`GET /lists/{id}/events` is a Server-Sent Events stream. The HTML UI may use another
transport if that is more idiomatic.

- Each event's data is JSON with a `type`, the subject's `id` and its new `version`, which
  is null for things without one. Types match the activity log's actions. Clients refetch.
- Without `Last-Event-ID`, the stream starts with whatever happens next.
- Events arrive within 2 seconds, including when the write went to another app instance.
- Reconnecting with `Last-Event-ID` replays missed events, or sends `reset` if they are
  no longer available.
- The stream closes within 5 seconds of a user losing access.
