# Domain

IDs are opaque strings of at most 64 URL-safe characters. Clients must not parse them.
Instants are UTC with millisecond precision.

## User

`id`, `email` (unique, case-insensitive), `name`, `time_zone` (IANA name),
`created_at`.

## List

`id`, `name` (1–200 characters), `colour` (`#rrggbb`), `version`, `created_at`,
`updated_at`, `deleted_at`. A list has members, each with one role:

| Can | Owner | Editor | Viewer |
|---|:-:|:-:|:-:|
| Read the list, its todos and activity | ✓ | ✓ | ✓ |
| Create, change, delete and restore todos | ✓ | ✓ | |
| Rename or recolour the list | ✓ | ✓ | |
| Manage members; delete and restore the list | ✓ | | |

- A list has exactly one owner, its creator. Ownership transfer is out of scope.
- Non-members get "not found", never "forbidden", so existence isn't leaked. A member
  whose role is too low gets "forbidden".
- Any member except the owner can leave.

## Todo

| Field | Notes |
|---|---|
| `id`, `list_id` | Todos don't move between lists |
| `title` | 1–500 characters |
| `description` | Plain text, up to 20,000 characters |
| `status` | `open`, `in_progress`, `done` or `cancelled` |
| `priority` | `none`, `low`, `medium` or `high` |
| `due` | Null, a date, or a local date-time with an IANA zone |
| `assignee_id` | Null or a current member of the list, in any role |
| `recurrence` | Null or a rule, see below |
| `estimate_minutes` | 0–100,000, where 0 means unknown. Added to live data, see [persistence](persistence.md#migrations). Not part of CalDAV |
| `completed_at` | Set on entering `done`, cleared on leaving it |
| `version` | Changes on every write; used for optimistic locking |
| `created_at`, `updated_at`, `deleted_at` | |

- A date-only todo is overdue once that date has ended in the *viewing user's* zone.
- A date-time keeps its wall-clock time and zone, so daylight saving changes don't
  shift it. Storing only a UTC instant is not enough.
- A local time that daylight saving skips means that much later; one that happens twice
  means the first.
- When a member leaves or is removed, their todos in that list become unassigned. This
  may take up to 5 seconds.

## Recurrence

A rule is an iCalendar `RRULE` limited to `FREQ` (`DAILY`, `WEEKLY`, `MONTHLY`,
`YEARLY`), `INTERVAL`, `BYDAY`, `BYMONTHDAY`, `COUNT` and `UNTIL`. It requires `due`.

- Occurrences are computed from an anchor: the value of `due` when it or the rule was last
  set by hand. The anchor is itself an occurrence only if it matches the rule.
- Weeks start on Monday. `COUNT` and `INTERVAL` go up to 9999. `UNTIL` is a date if `due` is
  one, and otherwise an instant ending in `Z`. `COUNT` and `UNTIL` can't be combined.
- A rule outside these limits is `invalid`, as is a rule on a todo without `due`.
- Marking a recurring todo `done` through the UI or JSON API logs a completion and moves
  `due` to the first occurrence that is after the current `due` and not yet overdue for
  the person completing it. `status` returns to `open`.
- Skipped occurrences count towards `COUNT`.
- If no occurrence remains, the todo stays `done`.

CalDAV clients advance recurring tasks themselves, so this doesn't apply there. See
[caldav.md](caldav.md#recurrence).

## Soft deletion

Deleting a todo or list sets `deleted_at`. Deleted items disappear from every normal
view, search, recommendation and CalDAV listing at once.

- Items can be listed in a trash view and restored for **30 days**, then are purged by
  the [sweeper](jobs.md#sweeping).
- Deleting a list hides its todos without marking each one. Restoring it brings back
  only the todos that weren't deleted individually. A todo can't be restored while its
  list is deleted.
- Purging is permanent, and includes attachments and activity.

## Activity

Each list has an append-only log of `actor_id`, `action`, `subject_id`, `at` and the
changed field names. Every successful change adds exactly one entry; rejected changes
add none, and a change that has effects elsewhere, such as unassigning a removed member's
todos, adds one for each. Changes made through CalDAV or MCP are logged too, with their `source`.

## Attachments

Up to 10 files per todo, 25 MB each. Files must be streamed rather than held in memory,
kept in S3-compatible storage, and served only to list members. Downloads must use
`Content-Disposition: attachment` and `X-Content-Type-Options: nosniff`.

Attaching and deleting files needs the same role as editing the todo, and is logged with
the todo as its subject. It doesn't change the todo's version. Files aren't in the trash,
but a deleted todo keeps its files until it is purged.
