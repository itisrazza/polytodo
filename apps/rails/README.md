# Polytodo on Rails

Rails 8.1 and Postgres. The baseline that other implementations are compared with.
Covers [tier 1](../../spec/README.md#tiers).

## Try it

```sh
docker compose up --build
```

Then open http://localhost:3000.

## Develop

Needs the Ruby in `.ruby-version` and Postgres 14 or later.

```sh
bundle install
bin/rails db:prepare
bin/rails server
```

`DATABASE_URL` overrides the default local connection.

## Test

Start the app in test mode, then run the shared tests from the repository root:

```sh
apps/rails/bin/conformance-server -p 3100
conformance/run http://localhost:3100
```

`bin/rubocop`, `bin/brakeman` and `bin/bundler-audit` check style and security.

## Production settings

| Variable | |
|---|---|
| `DATABASE_URL` | Required |
| `SECRET_KEY_BASE` | Required; generate with `bin/rails secret` |
| `PORT` | Defaults to 3000 |
| `WEB_CONCURRENCY`, `RAILS_MAX_THREADS` | Puma processes, and threads in each |

Run it behind a proxy that terminates TLS. Plain HTTP is redirected to HTTPS.
