"""Recommendations, reminders and sweeping. All of these depend on the time."""

import json
from pathlib import Path

import httpx
import pytest
from test_caldav import Dav, vtodo

from client import sign_up
from conftest import eventually, invitation_token

VECTORS = json.loads((Path(__file__).parent.parent.parent / "spec/vectors/recommendations.json").read_text())["cases"]
pytestmark = pytest.mark.clock


@pytest.fixture
def run_job(base_url):
    def run(name):
        assert httpx.post(f"{base_url}/__test__/jobs/{name}", timeout=60).status_code == 204

    return run


def recommended(api):
    return [item["todo"]["title"] for item in api.get("/recommendations/today").json()["items"]]


@pytest.mark.parametrize("case", VECTORS, ids=lambda case: case["name"])
def test_vectors(base_url, set_clock, mail_to, case):
    todos = sorted(case["todos"], key=lambda todo: todo["created_at"])
    set_clock(todos[0]["created_at"])
    api, other = sign_up(base_url, time_zone=case["time_zone"]), sign_up(base_url)
    lists = {"owner": api.list("Mine")}
    api.post(f"/lists/{lists['owner']['id']}/invitations", {"email": other.user["email"], "role": "editor"})
    other.post(f"/invitations/{invitation_token(mail_to(other.user['email']))}/accept", status=200)
    for number, role in enumerate(["editor", "viewer"], 1):
        if any(todo["my_role"] == role for todo in todos):
            lists[role] = other.list(role)
            other.post(f"/lists/{lists[role]['id']}/invitations", {"email": api.user["email"], "role": role})
            token = invitation_token(mail_to(api.user["email"], number))
            api.post(f"/invitations/{token}/accept", status=200)

    labels = {}
    for todo in todos:
        set_clock(todo["created_at"])
        owner = api if todo["my_role"] == "owner" else other
        assignee = {"me": api.user["id"], "other": other.user["id"], None: None}[todo["assignee"]]
        fields = {name: todo[name] for name in ("status", "priority", "due")}
        created = owner.todo(lists[todo["my_role"]], todo["title"], assignee_id=assignee, **fields)
        labels[created["id"]] = todo["id"]
        if todo["deleted"]:
            owner.delete(created)

    set_clock(case["now"])
    result = eventually(lambda: api.get("/recommendations/today").json()["items"])
    assert [
        {"id": labels[item["todo"]["id"]], "score": item["score"], "reasons": item["reasons"]} for item in result
    ] == case["expected"]


def test_a_day_is_settled_in_the_morning(base_url, set_clock, run_job):
    set_clock("2030-01-01T00:00:00Z")
    api = sign_up(base_url, time_zone="Asia/Tokyo")
    home = api.list()
    first, second = (api.todo(home, title, priority="high") for title in ("First", "Second"))
    set_clock("2030-01-01T19:59:00Z")  # 04:59 on the 2nd
    run_job("recommendations")
    third = api.todo(home, "Third", priority="high")
    set_clock("2030-01-01T20:01:00Z")
    run_job("recommendations")
    run_job("recommendations")
    api.todo(home, "Too late", priority="high")
    assert api.get("/recommendations/today").json()["date"] == "2030-01-02"
    assert recommended(api) == ["First", "Second", "Third"]

    api.patch(first, {"status": "done"})
    api.delete(second)
    assert recommended(api) == ["Third"]
    set_clock("2030-01-02T15:00:00Z")  # midnight
    assert recommended(api) == ["Third", "Too late"]
    api.patch(third, {"status": "cancelled"})
    assert recommended(api) == ["Too late"]


def test_nothing_yet_is_not_remembered(base_url, set_clock):
    set_clock("2030-01-01T12:00:00Z")
    api = sign_up(base_url)
    assert recommended(api) == []
    api.todo(api.list(), "Now there is", priority="low")
    assert recommended(api) == ["Now there is"]


def test_reminders(base_url, set_clock, run_job, mail_to):
    set_clock("2030-01-10T12:00:00Z")
    api = sign_up(base_url, time_zone="Pacific/Auckland")  # 01:00 on the 11th
    home, me = api.list(), api.user["id"]

    def remind():
        """Runs the job twice, then waits for a last email so that no others can be on their way."""
        run_job("reminders")
        run_job("reminders")
        other = sign_up(base_url)
        api.post(f"/lists/{home['id']}/invitations", {"email": other.user["email"], "role": "viewer"})
        mail_to(other.user["email"])
        messages = httpx.get("http://127.0.0.1:8025/mail", params={"to": api.user["email"]}).json()
        return sorted(message["subject"] + message["text"] for message in messages)

    def soon(title, hour, **fields):
        due = {"local": f"2030-01-11T{hour}:00:00", "time_zone": "UTC"}
        return api.todo(home, title, due=due, **{"assignee_id": me, **fields})

    changing = soon("changing", "11")
    soon("just too far off", "13")
    soon("unassigned", "11", assignee_id=None)
    soon("finished", "11", status="done")
    api.delete(soon("deleted", "11"))
    api.todo(home, "ends in 23 hours", due={"date": "2030-01-11"}, assignee_id=me)
    api.todo(home, "ends tomorrow", due={"date": "2030-01-12"}, assignee_id=me)
    api.todo(home, "missed", due={"date": "2030-01-10"}, assignee_id=me)

    sent = remind()
    assert len(sent) == 2
    assert "changing" in sent[0] + sent[1] and "ends in 23 hours" in sent[0] + sent[1]

    changing = api.patch(changing, {"priority": "high"}).json()
    assert len(remind()) == 2
    api.patch(changing, {"due": {"local": "2030-01-11T10:00:00", "time_zone": "UTC"}})
    assert len(remind()) == 3


def test_sweeping(base_url, set_clock, run_job):
    set_clock("2030-01-01T00:00:00Z")
    api = sign_up(base_url)
    home, dav = api.list("Home"), Dav(api)
    path = dav.collection(home)
    dav.put(f"{path}kept.ics", vtodo(summary="Kept"))
    doomed = api.todo(home, "Doomed")
    before = dav.sync(path)[0]
    api.delete(doomed)
    set_clock("2030-01-20T00:00:00Z")
    recent = api.todo(home, "Recently deleted")
    api.delete(recent)
    after = dav.sync(path)[0]
    dav.put(f"{path}later.ics", vtodo(summary="Later"))
    gone = api.list("Gone")
    api.todo(gone, "Inside")
    api.delete(gone)

    set_clock("2030-02-05T00:00:00Z")
    run_job("sweep")
    run_job("sweep")
    assert sorted(api.titles(home)) == ["Kept", "Later"]
    assert {item["id"] for item in api.pages("/trash")} == {recent["id"], gone["id"]}
    subjects = {entry["subject_id"] for entry in api.pages(f"/lists/{home['id']}/activity")}
    assert doomed["id"] not in subjects and recent["id"] in subjects

    # A client that never heard about the deletion has to start again. One that did needn't.
    dav.sync(path, before, status=403)
    assert [list(part) for part in dav.sync(path, after)[1:3]] == [[f"{path}later.ics"], []]
    assert set(dav.sync(path)[1]) == {f"{path}kept.ics", f"{path}later.ics"}

    set_clock("2030-03-05T00:00:00Z")
    run_job("sweep")
    assert api.pages("/trash") == []
    api.restore(gone, status=404)
    assert sorted(api.titles(home)) == ["Kept", "Later"]


def test_unknown_jobs(base_url):
    assert httpx.post(f"{base_url}/__test__/jobs/nonsense").status_code == 404
