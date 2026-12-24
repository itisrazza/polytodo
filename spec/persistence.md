# Persistence

The database is one of the things being compared, so there is no shared schema. This
document lists what an implementation must be able to *ask* and what it must
*guarantee*. How is up to the app, which should model data the way its database wants.

## Access patterns

| # | Pattern | Used by |
|---|---|---|
| 1 | User by email; credential by hash | Every request |
| 2 | Lists a user belongs to, with roles | Home page, CalDAV home |
| 3 | A user's role in a list | Every authorization check |
| 4 | Members of a list | Sharing |
| 5 | Todos in a list: any filter with any sort, paginated | List view |
| 6 | Todo by ID; by list and resource name; by list and `UID` | API, CalDAV |
| 7 | Todos in a list changed since sequence number *n*, including deleted | CalDAV sync |
| 8 | A user's open todos across all lists | Recommendations |
| 9 | Todos due between two instants, across all users | Reminders |
| 10 | Items deleted before an instant, across all users | Sweeper |
| 11 | Activity for a list, newest first | Activity view |
| 12 | Words in todos across a user's lists | Search |

Patterns 5, 8, 9, 10 and 12 are where non-relational designs have to work.

## Guarantees

1. **Atomic change.** A todo write, its version check, its list sequence number and its
   activity entry all happen or none do.
2. **Ordered sequence.** Within a list, a change is never visible before one with a lower
   number. This serializes writes per list, and its cost is worth measuring.
3. **Unique** email per user, and unique `UID` and resource name among live todos in a
   list, even under concurrent writes.
4. **Read your writes.** After a successful write, the same user sees it in patterns 1 to
   7, whichever instance serves them.
5. **Bounded lag.** Patterns 8, 9, 11 and 12 may lag by up to 5 seconds. Conformance
   polls rather than expecting immediate results.
6. **Nothing expired is visible.** Purging may be late, but an item past its retention
   is never returned.

## Where this bites

| Database | Watch for |
|---|---|
| Postgres | Sequences break guarantee 2; use a per-list counter row updated in the same transaction |
| MongoDB | Multi-document transactions need a replica set, even in development |
| DynamoDB | Uniqueness needs separate marker items. Global secondary indexes are eventually consistent, so they can't serve patterns 1 to 7 alone. Transactions have an item limit. TTL deletion is late and doesn't update `purged_through`. Full-text search needs another service |
| SQLite | One writer at a time makes guarantee 2 easy, but limits running several instances |

Extra services such as a search index or cache are allowed. List them in `NOTES.md` and
count them in cost and performance results.

## Migrations

Each app must show one change to live data without downtime: adding `estimate_minutes`
to todos, defaulting to 0, with old and new versions running together.
