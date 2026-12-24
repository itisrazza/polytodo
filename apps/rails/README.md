# Polytodo on Rails

Rails 8.1 and Postgres. The baseline that other implementations are compared with.
Covers [every tier](../../spec/README.md#tiers) and the optional AI features.
[NOTES.md](NOTES.md) says what that was like.

## Try it

```sh
docker compose up --build
```

Then open http://localhost:3000. The emails it sends appear at http://localhost:8025.

## Develop

Needs the Ruby in `.ruby-version` and Postgres 14 or later.

```sh
bundle install
bin/rails db:prepare
JOBS_IN_WEB=1 bin/rails server
```

`DATABASE_URL` overrides the default local connection. Attachments are kept in `storage/`
unless `S3_BUCKET` is set, and emails are sent to port 1025.

## Test

Start the app in test mode, then run the shared tests from the repository root:

```sh
apps/rails/bin/conformance-server -p 3100
conformance/run http://localhost:3100
```

`bin/rubocop`, `bin/brakeman` and `bin/bundler-audit` check style and security.

## Production

The image runs two kinds of process: the web server, which is the default and migrates the
database as it starts, and `bin/jobs`, which sends emails and does the scheduled work. Both
finish what they are doing on SIGTERM.

Run it behind a proxy that terminates TLS. Plain HTTP is redirected to HTTPS.
`/health/live` and `/health/ready` are for the proxy; ready means that the database answers.

| Required | |
|---|---|
| `APP_URL` | Where people reach the app, such as `https://todo.example.com`. Passkeys belong to its host |
| `DATABASE_URL` | |
| `MAIL_FROM` | The address that emails come from |
| `S3_BUCKET` | For attachments, in anything that speaks S3's protocol |
| `SECRET_KEY_BASE` | Generate with `bin/rails secret` |
| `SMTP_URL` | Such as `smtp://user:password@host:587` |

| Optional | |
|---|---|
| `S3_ENDPOINT`, `S3_REGION`, `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY` | For storage other than AWS, or without a machine role |
| `OIDC_ISSUER`, `OIDC_CLIENT_ID`, `OIDC_CLIENT_SECRET`, `OIDC_NAME` | Sign-in with an OpenID provider, and what its button calls it. The callback is `/sign-in/oidc/callback` |
| `AI_MODEL`, `ANTHROPIC_API_KEY` | Both are needed for AI features, which each person also has to turn on |
| `AI_DAILY_LIMIT`, `AI_TIMEOUT` | Requests for each person in a day (50), and seconds to wait for a reply (20) |
| `OTEL_EXPORTER_OTLP_ENDPOINT` | Where to send traces and metrics. The other standard `OTEL_*` variables work too |
| `PORT` | 3000 |
| `WEB_CONCURRENCY`, `RAILS_MAX_THREADS` | Puma processes (0, meaning a single one) and threads in each (3) |
| `JOB_CONCURRENCY`, `JOB_THREADS` | Job processes (1) and threads in each (3) |
| `RAILS_LOG_LEVEL` | `info` |
