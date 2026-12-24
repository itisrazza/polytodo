# MCP server

Lets a user's own agent work with their todos over the Model Context Protocol. It is
required for a complete implementation, even with our own [AI features](ai.md) off: the
app does no inference here, so it needs no model, provider or key.

## Connecting

- One endpoint, `/mcp`, using the Streamable HTTP transport.
- Requests carry an [API token](identity.md) as `Authorization: Bearer`. An agent can do
  only what that user can, and only read with a read-only token.
- Requests with an `Origin` header other than the app's own are refused with 403, to
  prevent DNS rebinding.
- A server with nothing to push answers GET with 405, rather than holding a stream open.
- Each app records the protocol version it supports in `NOTES.md`.

**Open question:** some hosted agents can connect only through OAuth, which would make
the app an authorization server. Tokens come first; decide on OAuth once they work.

## Tools

| Tool | Does |
|---|---|
| `list_lists` | Lists the user can read, with their role |
| `list_members` | Members of a list, for choosing an assignee |
| `list_todos` | Todos in a list, with the API's filters, sorts and cursors |
| `search_todos` | Search across lists, for `q` |
| `get_todo` | One todo, such as after a version conflict |
| `get_recommendations` | Today's recommendations, with scores and reasons |
| `create_todo` | Adds a todo |
| `update_todo` | Changes fields, including `status` |
| `delete_todo` | Soft-deletes a todo |
| `restore_todo` | Restores a deleted todo |

Managing members, deleting lists and permanent deletion are left out on purpose: the
worst an agent can do to a todo is recoverable.

Arguments have the API's names, with IDs as `list_id` and `todo_id`. A result is what
the API would answer, as structured content and as JSON text.

## Rules

- Tools share the JSON API's authorization, validation and activity log, with `mcp` as
  the `source`. They must not be a second implementation of the rules.
- `update_todo` and `delete_todo` require the todo's `version`. A stale one is an error
  that tells the agent to read the todo again.
- `create_todo` accepts an `idempotency_key`, since agents retry.
- Every tool has input and output schemas, and is annotated as read-only or destructive
  where that applies.
- Mistakes the agent can fix, such as invalid fields, are returned as tool errors with
  the API's field names and codes, not as protocol errors. The error's text is the API's
  problem JSON, with advice for the agent in `detail`.
- An argument the tool doesn't have is a mistake too. Ignoring a misspelt filter would
  return the wrong todos without a word.
- Todo text may have been written by someone else and may try to instruct the agent.
  Return it only in data fields, never in tool descriptions or server instructions.

Conformance drives the endpoint with a scripted MCP client, not a model.
