"""Paging, sorting, filtering, and the trash."""

import pytest

from client import codes, path_of, sign_up


def test_paging_lists(api):
    names = [f"List {n}" for n in range(5)]
    for name in names:
        api.list(name)
    assert [item["name"] for item in api.pages("/lists", limit=2)] == names
    assert api.get("/lists", params={"limit": 5}).json()["next_cursor"] is None


@pytest.mark.parametrize("sort", ["created_at", "-created_at", "due", "-due", "priority", "-priority"])
def test_paging_with_ties(api, home, sort):
    for n in range(7):
        fields = {"priority": "high"} if n % 3 else {}
        api.todo(home, str(n), due={"date": "2026-01-01"} if n % 2 else None, **fields)
    whole = api.titles(home, sort=sort)
    assert sorted(whole) == [str(n) for n in range(7)]
    assert api.titles(home, sort=sort, limit=1) == whole
    assert api.titles(home, sort=sort, limit=3) == whole


def test_paging_while_adding(api, home):
    for n in range(4):
        api.todo(home, str(n))
    path = f"/lists/{home['id']}/todos"
    first = api.get(path, params={"limit": 2, "sort": "-created_at"}).json()
    api.todo(home, "new")
    second = api.get(path, params={"limit": 2, "sort": "-created_at", "cursor": first["next_cursor"]}).json()
    assert [todo["title"] for todo in first["items"] + second["items"]] == ["3", "2", "1", "0"]


@pytest.mark.parametrize(
    ("params", "field"),
    [
        ({"limit": 0}, "limit"),
        ({"limit": 201}, "limit"),
        ({"limit": "ten"}, "limit"),
        ({"cursor": "nonsense"}, "cursor"),
        ({"cursor[]": "x"}, "cursor"),
        ({"sort": "title"}, "sort"),
        ({"status": "later"}, "status"),
        ({"priority": "1"}, "priority"),
        ({"due_before": "tomorrow"}, "due_before"),
        ({"due_after": "2026-01-01"}, "due_after"),
    ],
)
def test_bad_parameters(api, home, params, field):
    assert codes(api.get(f"/lists/{home['id']}/todos", params=params, status=422)) == {field: "invalid"}


def test_sorting_and_filtering_by_due(api, home):
    def at(local, time_zone):
        return {"local": local, "time_zone": time_zone}

    api.todo(home, "never")
    api.todo(home, "date", due={"date": "2026-03-10"})  # ends at midnight UTC on the 11th
    api.todo(home, "auckland", due=at("2026-03-11T12:00:00", "Pacific/Auckland"))  # 23:00 UTC on the 10th
    api.todo(home, "new york", due=at("2026-03-10T20:30:00", "America/New_York"))  # 00:30 UTC on the 11th
    assert api.titles(home, sort="due") == ["auckland", "date", "new york", "never"]
    assert api.titles(home, sort="-due") == ["new york", "date", "auckland", "never"]

    midnight = "2026-03-11T00:00:00Z"
    assert api.titles(home, sort="due", due_before=midnight) == ["auckland"]
    assert api.titles(home, sort="due", due_after=midnight) == ["date", "new york"]
    assert api.titles(home, due_after="2026-03-11T01:00:00+01:00", due_before="2026-03-11T00:30:00Z") == ["date"]


def test_daylight_saving(api, home):
    # On 2026-03-29 Berlin skips 02:00 to 03:00; on 2026-10-25 it repeats it.
    skipped = {"local": "2026-03-29T02:30:00", "time_zone": "Europe/Berlin"}
    repeated = {"local": "2026-10-25T02:30:00", "time_zone": "Europe/Berlin"}
    assert api.todo(home, "skipped", due=skipped)["due"] == skipped
    assert api.todo(home, "repeated", due=repeated)["due"] == repeated
    assert api.titles(home, due_after="2026-03-29T01:30:00Z", due_before="2026-03-29T01:30:01Z") == ["skipped"]
    assert api.titles(home, due_after="2026-10-25T00:30:00Z", due_before="2026-10-25T00:30:01Z") == ["repeated"]


def test_filters_combine_with_sorts(api, home):
    for title, status, priority in [
        ("a", "open", "low"),
        ("b", "done", "high"),
        ("c", "open", "high"),
        ("d", "open", "none"),
        ("e", "open", "medium"),
    ]:
        api.todo(home, title, status=status, priority=priority)
    assert api.titles(home, sort="-priority", status="open") == ["c", "e", "a", "d"]
    assert api.titles(home, sort="priority", status="open", limit=2) == ["d", "a", "e", "c"]
    assert api.titles(home, status="open", priority="high") == ["c"]


def test_deleting_and_restoring_a_todo(api, home):
    todo = api.todo(home, "Gone")
    api.todo(home, "Kept")
    api.delete(todo)
    api.get(path_of(todo), status=404)
    api.patch(todo, {"title": "x"}, status=404)
    api.delete(todo, status=404)
    assert api.titles(home) == ["Kept"]
    (item,) = api.pages("/trash")
    assert (item["type"], item["id"], item["list_id"], item["title"]) == ("todo", todo["id"], home["id"], "Gone")

    restored = api.restore(todo).json()
    assert restored["version"] not in (todo["version"],)
    assert api.titles(home) == ["Gone", "Kept"]
    assert api.pages("/trash") == []
    assert api.restore(todo).json() == restored


def test_deleting_and_restoring_a_list(api, home):
    todo, deleted_before = api.todo(home, "Inside"), api.todo(home, "Deleted before")
    api.delete(deleted_before)
    api.delete(home)
    for item in (home, todo):
        api.get(path_of(item), status=404)
    api.get(f"/lists/{home['id']}/todos", status=404)
    api.post(f"/lists/{home['id']}/todos", {"title": "x"}, status=404)
    api.restore(deleted_before, status=404)
    assert [(item["type"], item["title"]) for item in api.pages("/trash")] == [("list", "Home")]

    api.restore(home)
    assert api.titles(home) == ["Inside"]
    assert [item["title"] for item in api.pages("/trash")] == ["Deleted before"]


def test_trash_pages_in_order(api, home):
    expected = []
    for n in range(3):
        for item in (api.todo(home, f"todo {n}"), api.list(f"list {n}")):
            api.delete(item)
            expected.insert(0, item["id"])
    assert [item["id"] for item in api.pages("/trash", limit=2)] == expected


@pytest.mark.clock
def test_trash_expires_after_30_days(base_url, set_clock):
    set_clock("2030-01-01T12:00:00Z")
    api = sign_up(base_url)
    home, other = api.list("Home"), api.list("Other")
    todo = api.todo(home)
    api.delete(todo)
    api.delete(other)
    assert {item["purge_at"] for item in api.pages("/trash")} == {"2030-01-31T12:00:00.000Z"}

    set_clock("2030-01-31T11:59:00Z")
    assert len(api.pages("/trash")) == 2
    api.delete(api.restore(other).json())

    set_clock("2030-01-31T12:01:00Z")
    assert [item["title"] for item in api.pages("/trash")] == ["Other"]
    api.restore(todo, status=404)
