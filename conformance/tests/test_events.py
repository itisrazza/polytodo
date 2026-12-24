"""Live updates over Server-Sent Events."""

import json
import queue
import threading
import time
from concurrent.futures import ThreadPoolExecutor

import httpx
import pytest

from client import sign_in


class Stream:
    """Reads a list's events in the background."""

    def __init__(self, api, item, last_event_id=None):
        self.events = queue.Queue()
        self.closed = threading.Event()
        headers = {"Authorization": f"Bearer {api.token}"}
        if last_event_id is not None:
            headers["Last-Event-ID"] = str(last_event_id)
        url = f"{api.base_url}/api/v1/lists/{item['id']}/events"
        self.request = httpx.stream("GET", url, headers=headers, timeout=30)
        self.response = self.request.__enter__()
        assert self.response.status_code == 200
        assert self.response.headers["Content-Type"].startswith("text/event-stream")
        self.lines = self.response.iter_lines()
        threading.Thread(target=self.read, daemon=True).start()

    def read(self):
        event = {}
        try:
            for line in self.lines:
                if line.startswith("id:"):
                    event["event_id"] = line[3:].strip()
                elif line.startswith("data:"):
                    event.update(json.loads(line[5:]))
                elif not line and event:
                    self.events.put(event)
                    event = {}
        except httpx.HTTPError:
            pass
        self.closed.set()

    def next(self, timeout=3):
        return self.events.get(timeout=timeout)

    def types(self, count):
        return [self.next()["type"] for _ in range(count)]


@pytest.fixture
def listen():
    streams = []

    def start(*args, **options):
        stream = Stream(*args, **options)
        streams.append(stream)
        time.sleep(0.5)  # a stream starts with what happens after it opens
        return stream

    yield start
    for stream in streams:
        stream.response.close()


def test_events_reach_every_member(api, home, join, listen):
    guest = join(home, "viewer")
    streams = [listen(api, home), listen(guest, home)]
    started = time.monotonic()
    todo = api.todo(home)
    for stream in streams:
        event = stream.next()
        assert (event["type"], event["id"], event["version"]) == ("todo.created", todo["id"], todo["version"])
    assert time.monotonic() - started < 2
    changed = api.patch(todo, {"title": "New"}).json()
    assert streams[1].next()["version"] == changed["version"]


def test_events_stay_within_their_list(api, home, listen):
    stream = listen(api, home)
    api.todo(api.list("Other"))
    api.todo(home, "Here")
    assert stream.next()["type"] == "todo.created"
    assert stream.events.empty()


def test_reconnecting_replays_what_was_missed(api, home, listen):
    first = listen(api, home)
    api.todo(home, "Seen")
    seen = first.next()["event_id"]
    first.response.close()
    api.delete(api.todo(home, "Missed"))
    assert listen(api, home, last_event_id=seen).types(2) == ["todo.created", "todo.deleted"]


def test_reconnecting_with_an_unknown_event(api, home, listen):
    stream = listen(api, home, last_event_id=999_999)
    assert stream.next()["type"] == "reset"
    api.todo(home)
    assert stream.next()["type"] == "todo.created"


def test_streams_close_when_access_ends(api, base_url, home, join, listen):
    guest = join(home)
    other = sign_in(base_url, api.user["email"])
    removed, revoked, kept = listen(guest, home), listen(other, home), listen(api, home)
    api.request("DELETE", f"/lists/{home['id']}/members/{guest.user['id']}", status=204)
    other.request("DELETE", "/sessions/current", status=204)
    assert removed.closed.wait(5)
    assert revoked.closed.wait(5)
    assert not kept.closed.is_set()
    api.delete(home)
    assert kept.closed.wait(5)


def test_many_streams_do_not_block_requests(api, home, listen):
    with ThreadPoolExecutor(20) as pool:
        streams = list(pool.map(lambda _: listen(api, home), range(20)))
    api.todo(home)
    for stream in streams:
        assert stream.next()["type"] == "todo.created"


def test_events_need_access(api, base_url, home, anonymous):
    anonymous.get(f"/lists/{home['id']}/events", status=401)
    api.get("/lists/00000000-0000-7000-8000-000000000000/events", status=404)


def test_concurrent_changes_arrive_in_order(api, home, listen):
    stream = listen(api, home)
    with ThreadPoolExecutor(8) as pool:
        created = {todo["id"] for todo in pool.map(lambda n: api.todo(home, str(n)), range(24))}
    events = [stream.next() for _ in range(24)]
    assert {event["id"] for event in events} == created
    ids = [int(event["event_id"]) for event in events if event["event_id"].isdigit()]
    assert ids == sorted(ids)
