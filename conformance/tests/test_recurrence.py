"""Recurring todos, through the JSON API."""

import pytest

from client import codes, sign_up


@pytest.mark.parametrize(
    "rule",
    [
        "weekly",
        "FREQ=HOURLY",
        "FREQ=WEEKLY;BYMONTH=1",
        "FREQ=WEEKLY;BYMONTHDAY=1",
        "FREQ=DAILY;BYDAY=1MO",
        "FREQ=MONTHLY;BYDAY=6MO",
        "FREQ=MONTHLY;BYMONTHDAY=32",
        "FREQ=DAILY;INTERVAL=0",
        "FREQ=DAILY;COUNT=2;UNTIL=20300101",
        "FREQ=DAILY;UNTIL=20300101T000000Z",
        "FREQ=DAILY;FREQ=DAILY",
        "INTERVAL=2",
    ],
)
def test_unsupported_rules(api, home, rule):
    body = {"title": "x", "due": {"date": "2029-01-01"}, "recurrence": rule}
    assert codes(api.post(f"/lists/{home['id']}/todos", body, status=422)) == {"recurrence": "invalid"}


def test_a_rule_needs_a_due_date(api, home):
    body = {"title": "x", "recurrence": "FREQ=DAILY"}
    assert codes(api.post(f"/lists/{home['id']}/todos", body, status=422)) == {"recurrence": "invalid"}
    todo = api.todo(home, due={"date": "2029-01-01"}, recurrence="FREQ=DAILY")
    assert codes(api.patch(todo, {"due": None}, status=422)) == {"recurrence": "invalid"}
    todo = api.patch(todo, {"due": None, "recurrence": None}).json()
    assert (todo["due"], todo["recurrence"]) == (None, None)


# Each starts at the first date given and is completed until it stops. All are in the future.
@pytest.mark.parametrize(
    ("rule", "dates"),
    [
        ("FREQ=DAILY;INTERVAL=3", ["2050-01-30", "2050-02-02", "2050-02-05"]),
        ("FREQ=WEEKLY;BYDAY=MO,TH", ["2050-01-03", "2050-01-06", "2050-01-10"]),
        ("FREQ=WEEKLY;INTERVAL=2;BYDAY=SU,MO", ["2050-01-03", "2050-01-09", "2050-01-17"]),
        ("FREQ=MONTHLY", ["2050-01-31", "2050-03-31", "2050-05-31"]),
        ("FREQ=MONTHLY;BYMONTHDAY=-1", ["2050-01-31", "2050-02-28", "2050-03-31"]),
        ("FREQ=MONTHLY;BYDAY=-1FR", ["2050-01-28", "2050-02-25", "2050-03-25"]),
        ("FREQ=MONTHLY;BYDAY=FR;BYMONTHDAY=13", ["2050-05-13", "2051-01-13", "2051-10-13"]),
        ("FREQ=YEARLY", ["2052-02-29", "2056-02-29"]),
        ("FREQ=DAILY;COUNT=3", ["2050-01-01", "2050-01-02", "2050-01-03", None]),
        ("FREQ=DAILY;UNTIL=20500102", ["2050-01-01", "2050-01-02", None]),
    ],
)
def test_occurrences(api, home, rule, dates):
    todo = api.todo(home, due={"date": dates[0]}, recurrence=rule)
    for date in dates[1:]:
        before, todo = todo, api.patch(todo, {"status": "done"}).json()
        if date is None:
            assert (todo["status"], todo["due"]) == ("done", before["due"])
        else:
            assert (todo["status"], todo["due"], todo["completed_at"]) == ("open", {"date": date}, None)
    actions = [entry["action"] for entry in api.pages(f"/lists/{home['id']}/activity")]
    assert actions.count("todo.completed") == len([date for date in dates[1:] if date])


@pytest.mark.clock
def test_completing_late_skips_to_the_present(base_url, set_clock):
    set_clock("2030-01-01T09:00:00Z")
    api = sign_up(base_url, time_zone="Pacific/Auckland")
    home = api.list()
    daily = api.todo(home, due={"date": "2030-01-01"}, recurrence="FREQ=DAILY;COUNT=12")
    local = {"local": "2030-01-01T07:30:00", "time_zone": "Europe/London"}
    timed = api.todo(home, due=local, recurrence="FREQ=DAILY")
    set_clock("2030-01-10T12:00:00Z")  # already the 11th in Auckland
    daily = api.patch(daily, {"status": "done"}).json()
    assert daily["due"] == {"date": "2030-01-11"}
    timed = api.patch(timed, {"status": "done"}).json()
    assert timed["due"] == {**local, "local": "2030-01-11T07:30:00"}
    # Skipped occurrences count: one of the twelve is left.
    daily = api.patch(daily, {"status": "done"}).json()
    assert daily["due"] == {"date": "2030-01-12"}
    assert api.patch(daily, {"status": "done"}).json()["status"] == "done"


def test_the_wall_clock_time_survives_daylight_saving(api, home):
    due = {"local": "2050-03-26T09:00:00", "time_zone": "Europe/Berlin"}  # changes on the 27th
    todo = api.todo(home, due=due, recurrence="FREQ=DAILY;UNTIL=20500327T070000Z")
    todo = api.patch(todo, {"status": "done"}).json()
    assert todo["due"] == {**due, "local": "2050-03-27T09:00:00"}
    assert api.patch(todo, {"status": "done"}).json()["status"] == "done"
