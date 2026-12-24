# Operations

## Running

- Configuration comes from environment variables. The app refuses to start if something
  required is missing.
- `GET /health/live` and `/health/ready` need no sign-in.
- `docker compose up` in an app's directory starts it with everything it needs.
- At least two web instances and two workers must be able to run together.
- `GET /health/live` says the process is up. `GET /health/ready` also checks what it
  depends on, and returns `503` if something is unavailable.
- On `SIGTERM` the app stops accepting work, finishes requests, closes live streams and
  returns unfinished jobs to the queue, all within 30 seconds.

## Telemetry

OpenTelemetry traces and metrics over OTLP, and JSON logs with trace IDs. One trace must
follow a request through its database calls and into any job it starts. Credentials,
todo text and email addresses must not be logged.

## Test mode

Conformance never touches the database, so it needs a few hooks. With
`POLYTODO_TEST_MODE=1`, the app serves:

| Endpoint | Does |
|---|---|
| `POST /__test__/reset` | Deletes all data and returns the clock to real time |
| `POST /__test__/clock` | Takes `{"now": …}`: an instant that application logic then sees as the fixed current time, or `null` for real time |
| `POST /__test__/jobs/{name}` | Runs `recommendations`, `reminders` or `sweep`, returning when done |

They return `204`. Without the variable these routes must not exist. The app must refuse to start if it is
set together with a production configuration. Email goes to a local SMTP catcher that
the tests read.

## Measuring

Use the same seed data, load scripts and hardware, and publish them with the results.
Record at least:

- **Performance:** latency at p50 and p99, throughput, memory, cold start, job
  throughput, and writes per second to a *single* list
- **Development:** lines of code, direct dependencies, build and test time, image size
- **Operation:** deployment steps, monthly cost idle and under load

Turn test mode off when benchmarking.
