# polytodo

The same to-do app, built end to end several times over, to compare languages,
frameworks, databases, servers and clouds.

It is a to-do app with awkward parts on purpose: CalDAV, sync tombstones, shared
lists, live updates, recurring deadlines, background jobs and optional AI features.

## How it works

- [`spec/`](spec/) says what every implementation must do. It describes behaviour,
  not tables, so the database can vary as well as the framework.
- `conformance/` will hold black-box tests that run unchanged against every
  implementation, over HTTP, CalDAV and a browser.
- `apps/<framework>-<database>/` will hold the implementations.
- `bench/`, `deploy/` and `results/` will hold load scripts, deployment targets and
  measurements.

An implementation counts as done when it passes conformance for the
[tiers](spec/README.md#tiers) it claims.

## Planned implementations

| App | Why |
|---|---|
| `rails-postgres` | Baseline: many built-ins, relational |
| `go-postgres` | Same database as the baseline, few built-ins |
| `go-dynamodb` | Same language as the previous one, very different database |
| `rails-mongodb` | What Rails is like without Active Record |

Later candidates: Phoenix, Django, Spring Boot, ASP.NET Core, and a TypeScript stack.

## Comparing fairly

If two apps differ in both framework and database, a difference between them can't be
pinned on either. Only draw conclusions from **pairs that differ in one thing**. The
first four apps give three such pairs:

- framework: `rails-postgres` and `go-postgres`
- database: `go-postgres` and `go-dynamodb`
- database: `rails-postgres` and `rails-mongodb`

Each app should be idiomatic for its stack. Don't port Rails into Go, or a relational
schema into DynamoDB. Each keeps a `NOTES.md` saying what was built in, what needed a
library, and what hurt.
