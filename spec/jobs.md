# Background jobs

Jobs may run more than once and at the same time on several workers. The outcome must be
the same as running once.

## Recommendations

Up to 5 todos per user per day, generated at 05:00 in the user's zone and available from
`/recommendations/today` and the home page. If they don't exist yet when asked for, they
are generated then. A day's list doesn't change once generated, but items that are since
completed, cancelled, deleted or no longer accessible are left out. An empty list isn't
kept, so that someone who has just signed up isn't stuck with it.

Candidates are live `open` or `in_progress` todos in lists the user belongs to that are
assigned to them, or unassigned in a list they own.

The score is the sum of:

| Part | Points |
|---|---|
| Overdue by *n* days | 50 + 2 × min(*n*, 10) |
| Due today / in 1 day / in 2–3 / in 4–7 | 50 / 35 / 25 / 10 |
| Priority high / medium / low | 30 / 15 / 5 |
| Age | 1 per 7 full days since creation, up to 10 |
| `in_progress` | 10 |

Days are differences between calendar dates in the user's zone. A due date-time is
converted to that zone first. Todos scoring 0 are left out.

Ties are broken by earliest `due`, compared as when [sorting](domain.md) (none last), then oldest `created_at`, then `title`
in code point order, then `id`.

Each result includes its `score` and `reasons`: any of `overdue`, `due_today`,
`due_soon`, `priority`, `age`, `in_progress`, in that order, for parts above 0.

[`vectors/recommendations.json`](vectors/recommendations.json) has worked examples that
every implementation must reproduce.

## Reminders

Assignees get an email when a todo becomes due within 24 hours; date-only todos count as
due at the end of the day in the assignee's zone. At most one email is sent per todo, per
due value, per assignee. Changing `due` allows another. A failed send is retried with
backoff.

No system can guarantee exactly one email if a worker dies mid-send. Say in `NOTES.md`
which way the app errs.

## Sweeping

Runs daily. It permanently removes:

- todos and lists deleted more than 30 days ago, with their activity and attachments
- expired sessions, invitations and idempotency keys
- uploaded files never attached to a todo, after 24 hours

Purging a todo raises its list's `purged_through` in the same atomic step, or before it.
Raising it late would let a client miss the deletion. Work is done in batches, and an
interrupted sweep can safely be run again.
