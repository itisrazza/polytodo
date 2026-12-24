# Specification

Status: **draft**. Expect changes until the first implementation passes conformance.

| Document | Covers |
|---|---|
| [domain.md](domain.md) | Lists, todos, roles, recurrence, soft deletion |
| [identity.md](identity.md) | Sign-in, sessions, tokens, app passwords |
| [api.md](api.md) | JSON API conventions, resources, live updates |
| [caldav.md](caldav.md) | Todos as `VTODO`s, sync |
| [persistence.md](persistence.md) | Access patterns and guarantees for any database |
| [mcp.md](mcp.md) | MCP server for users' own agents |
| [jobs.md](jobs.md) | Recommendations, reminders, sweeping |
| [ai.md](ai.md) | Optional AI features |
| [operations.md](operations.md) | Configuration, telemetry, test mode |

"Must" is tested by conformance wherever it is observable from outside. "Should" is a
strong default; explain departures in the app's `NOTES.md`.

## Tiers

Tiers let an implementation be useful before it is complete.

| Tier | Contents |
|---|---|
| **1. Core** | Password sign-in, lists, todos, soft deletion, HTML UI, JSON API, optimistic locking, health checks |
| **2. Collaboration** | Roles, invitations, assignees, activity log, live updates |
| **3. CalDAV** | App passwords, `VTODO`s, incremental sync |
| **4. Background** | Recommendations, reminder emails, sweeping |
| **5. Rich** | Recurrence, attachments, search, passkeys, OIDC |
| **6. Agents** | MCP server |
| **AI** (optional) | Quick add, daily briefing |

Tiers 1 to 6 make a complete implementation. AI is reported separately and never
affects whether an app is complete.
