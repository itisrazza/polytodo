# Conformance tests

Black-box tests for any Polytodo implementation. They need
[uv](https://docs.astral.sh/uv/) and an app running in
[test mode](../spec/operations.md#test-mode), with its mail sent to `localhost:1025`,
where `run` starts a fake server. **They delete all of that app's data.**

```sh
./run http://localhost:3000
```

Options after the URL go to pytest, for example `-k idempotency`.

Browser tests use Playwright's Chromium (`uv run playwright install chromium`), or the
browser that `CHROMIUM_PATH` points to.

Each test signs up its own user, so tests run in parallel. Tests marked `clock` run by
themselves, because the clock is shared by the whole app. The API client checks every
response against [`openapi.yaml`](../spec/openapi.yaml), so tests only assert behaviour.

Every tier is covered. Tests of the optional AI features are skipped for apps without them.
