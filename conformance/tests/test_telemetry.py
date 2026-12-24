"""Traces and metrics, sent over OTLP to a fake collector."""

import secrets

import httpx

from client import Api, unique_email
from conftest import eventually

COLLECTOR = "http://127.0.0.1:8025/otlp"
SERVER, CLIENT, CONSUMER = 2, 3, 5


def trace(api):
    """Sends api's requests as part of one new trace, and returns its ID."""
    trace_id = secrets.token_hex(16)
    api.http.headers["traceparent"] = f"00-{trace_id}-{secrets.token_hex(8)}-01"
    return trace_id


def spans(trace_id, ready):
    def received():
        found = httpx.get(f"{COLLECTOR}/spans", params={"trace": trace_id}).json()
        return ready(found) and found

    return eventually(received, seconds=15)


def ancestors(span, found):
    by_id = {other["id"]: other for other in found}
    while span := by_id.get(span["parent"]):
        yield span


def test_a_trace_follows_a_request_into_its_queries_and_jobs(api, home, mail_to):
    address = unique_email()
    trace_id = trace(api)
    api.post(f"/lists/{home['id']}/invitations", {"email": address, "role": "viewer"})
    mail_to(address)

    def ready(found):
        return {SERVER, CLIENT, CONSUMER} <= {span["kind"] for span in found}

    found = spans(trace_id, ready)
    (request,) = [span for span in found if span["kind"] == SERVER]
    assert any(span["kind"] == CLIENT and request in ancestors(span, found) for span in found), "no queries"
    job = next(span for span in found if span["kind"] == CONSUMER)
    assert request in ancestors(job, found)


def test_nothing_private_is_sent(base_url, api, home, join):
    title, words, address = (f"private{secrets.token_hex(8)}" for _ in range(3))
    trace_id = trace(api)
    todo = api.post(f"/lists/{home['id']}/todos", {"title": title, "description": words}).json()
    api.get("/search", params={"q": words})
    api.patch(todo, {"title": f"{title} again"})
    invitation = {"email": f"{address}@example.com", "role": "viewer"}
    api.post(f"/lists/{home['id']}/invitations", invitation)
    wrong = Api(base_url)
    wrong.http.headers["traceparent"] = api.http.headers["traceparent"]
    wrong.post("/sessions", {"email": invitation["email"], "password": words}, status=401)
    secret = secrets.token_urlsafe(32)
    api.post(f"/invitations/{secret}/accept", status=404)

    def ready(found):
        return sum(span["kind"] == SERVER for span in found) >= 6 and any(span["kind"] == CONSUMER for span in found)

    everything = str(spans(trace_id, ready))
    for private in [title, words, address, secret, api.token]:
        assert private not in everything


def test_metrics(api):
    api.get("/me")
    assert eventually(lambda: "http.server.request.duration" in httpx.get(f"{COLLECTOR}/metrics").json(), seconds=15)
