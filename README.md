# polytodo

The same to-do app, built end to end several times over, to compare languages,
frameworks, databases, servers and clouds.

It is a to-do app with awkward parts on purpose: CalDAV, sync tombstones, shared
lists, live updates, recurring deadlines, background jobs, an MCP server and optional
AI features.

## How it works

- [`spec/`](spec/) says what every implementation must do. It describes behaviour,
  not tables, so the database can vary as well as the framework.
- [`conformance/`](conformance/) has black-box tests that run unchanged against every
  implementation, over HTTP, CalDAV and a browser.
- `apps/{framework}[-{variation}]/` holds the implementations.
- `bench/`, `deploy/` and `results/` will hold load scripts, deployment targets and
  measurements.

An implementation counts as done when it passes conformance for the
[tiers](spec/README.md#tiers) it claims.

## Planned implementations

Apps are named `apps/{framework}[-{variation}]`. The plain name uses Postgres and the
stack's usual choices; a variation says what it changes.

| App | Stack | Why |
|---|---|---|
| `rails` | Ruby on Rails | Baseline: many built-ins |
| `aspnetcore` | C#, ASP.NET Core | Many built-ins, but compiled and statically typed |
| `go` | Go, standard library first | Few built-ins |
| `nextjs` | TypeScript, Next.js | UI-first, and often hosted serverless |
| `axum` | Rust, Axum | The extra challenge: few built-ins and strict ownership |
| `rails-mongodb` | Rails on MongoDB | What Rails is like without Active Record |
| `go-dynamodb` | Go on DynamoDB | A very different data model |

Next.js should be a revealing one. Its route handlers don't cover `PROPFIND` or `REPORT`,
and it has no built-in job runner, so CalDAV and background work need something beside it.

Later candidates: Phoenix, Django and Spring Boot.

So far there is [`rails`](apps/rails/), covering every tier and the optional AI features.

## Comparing fairly

If two apps differ in both framework and database, a difference between them can't be
pinned on either. Only draw conclusions from **comparisons that change one thing**:

- framework: any of the plain apps with each other, as all use Postgres
- database: a variation with its plain app, such as `go` and `go-dynamodb`

Each app should be idiomatic for its stack. Don't port Rails into Go, or a relational
schema into DynamoDB. Each keeps a `NOTES.md` saying what was built in, what needed a
library, and what hurt.
