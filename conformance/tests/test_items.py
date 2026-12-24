"""Lists and todos: fields, locking, idempotency and access."""

from concurrent.futures import ThreadPoolExecutor

import pytest

from client import codes, etag, path_of, sign_up

LONG_AGO = {"date": "2020-02-29"}
EVENING = {"local": "2026-07-01T20:30:00", "time_zone": "America/New_York"}


def test_list_lifecycle(api):
    created = api.post("/lists", {"name": "Work", "colour": "#FF8800"})
    item = created.json()
    assert (item["name"], item["colour"], item["role"]) == ("Work", "#ff8800", "owner")
    assert created.headers["ETag"] == etag(item)
    assert api.get(path_of(item)).json() == item

    changed = api.patch(item, {"name": "Job"}).json()
    assert (changed["name"], changed["colour"]) == ("Job", "#ff8800")
    assert changed["version"] != item["version"]
    assert api.get("/lists").json()["items"] == [changed]


@pytest.mark.parametrize(
    ("fields", "expected"),
    [
        ({}, {"name": "required"}),
        ({"name": "\t "}, {"name": "required"}),
        ({"name": 5}, {"name": "invalid"}),
        ({"name": "a\0b"}, {"name": "invalid"}),
        ({"name": "x" * 201}, {"name": "too_long"}),
        ({"name": "x", "colour": "red"}, {"colour": "invalid"}),
        ({"name": "x", "colour": None}, {"colour": "required"}),
        ({"name": "x", "deleted_at": None}, {"deleted_at": "unknown_field"}),
    ],
)
def test_list_validation(api, fields, expected):
    assert codes(api.post("/lists", fields, status=422)) == expected


def test_todo_defaults(api, home):
    todo = api.todo(home, "Buy milk")
    assert todo["list_id"] == home["id"]
    assert (todo["description"], todo["status"], todo["priority"]) == ("", "open", "none")
    assert (todo["due"], todo["completed_at"], todo["estimate_minutes"]) == (None, None, 0)


def test_todo_changes(api, home):
    todo = api.todo(home, "Call", description="Before noon", priority="high", due=EVENING)
    assert (todo["priority"], todo["due"]) == ("high", EVENING)

    assert api.patch(todo, {"estimate_minutes": 100_000}).json()["estimate_minutes"] == 100_000
    todo = api.get(path_of(todo)).json()
    todo = api.patch(todo, {"due": LONG_AGO}).json()
    assert (todo["due"], todo["description"]) == (LONG_AGO, "Before noon")
    todo = api.patch(todo, {"due": None, "description": None, "status": "in_progress"}).json()
    assert (todo["due"], todo["description"], todo["status"]) == (None, "", "in_progress")
    assert api.get(path_of(todo)).json() == todo


def test_completed_at_follows_status(api, home):
    todo = api.patch(api.todo(home), {"status": "done"}).json()
    assert todo["completed_at"]
    assert api.patch(todo, {"title": "Renamed"}).json()["completed_at"] == todo["completed_at"]
    todo = api.get(path_of(todo)).json()
    assert api.patch(todo, {"status": "cancelled"}).json()["completed_at"] is None


@pytest.mark.parametrize(
    ("fields", "expected"),
    [
        ({"title": None}, {"title": "required"}),
        ({"title": "x" * 501}, {"title": "too_long"}),
        ({"description": "x" * 20_001}, {"description": "too_long"}),
        ({"status": "later"}, {"status": "invalid"}),
        ({"status": None}, {"status": "required"}),
        ({"priority": 3}, {"priority": "invalid"}),
        ({"estimate_minutes": None}, {"estimate_minutes": "required"}),
        ({"estimate_minutes": "5"}, {"estimate_minutes": "invalid"}),
        ({"estimate_minutes": 1.5}, {"estimate_minutes": "invalid"}),
        ({"estimate_minutes": -1}, {"estimate_minutes": "invalid"}),
        ({"estimate_minutes": 10**30}, {"estimate_minutes": "invalid"}),
        ({"due": "2026-01-01"}, {"due": "invalid"}),
        ({"due": {}}, {"due": "invalid"}),
        ({"due": {"date": "2026-02-30"}}, {"due": "invalid"}),
        ({"due": {"date": "2026-01-01", "time_zone": "UTC"}}, {"due": "invalid"}),
        ({"due": {"local": "2026-01-01T10:00:00"}}, {"due": "invalid"}),
        ({"due": {"local": "2026-01-01T24:00:00", "time_zone": "UTC"}}, {"due": "invalid"}),
        ({"due": {"local": "2026-01-01T10:00:00Z", "time_zone": "UTC"}}, {"due": "invalid"}),
        ({"due": {"local": "2026-01-01T10:00:00", "time_zone": "+02:00"}}, {"due": "invalid"}),
        ({"status": "x", "priority": "y"}, {"status": "invalid", "priority": "invalid"}),
    ],
)
def test_todo_validation(api, home, fields, expected):
    path = f"/lists/{home['id']}/todos"
    assert codes(api.post(path, {"title": "x", **fields}, status=422)) == expected
    todo = api.todo(home)
    assert codes(api.patch(todo, fields, status=422)) == expected
    assert api.get(path_of(todo)).json() == todo


def test_text_is_kept_exactly_and_measured_in_code_points(api, home):
    title = "🧑‍🚀 <b>&amp;</b> 'quotes' \u202eשלום "
    assert api.todo(home, title)["title"] == title
    assert api.todo(home, "🎉" * 500)["title"] == "🎉" * 500


def test_changes_need_the_current_version(api, home):
    todo = api.todo(home)
    for item in (home, todo):
        field = "name" if item is home else "title"
        api.request("PATCH", path_of(item), {field: "x"}, status=428)
        api.request("DELETE", path_of(item), status=428)
        api.patch(item, {field: "First"})
        api.patch(item, {field: "Second"}, status=412)
        api.delete(item, status=412)
        assert api.get(path_of(item)).json()[field] == "First"


def test_only_one_racing_change_wins(api, home):
    todo = api.todo(home)

    def change(n):
        options = {"json": {"title": f"Writer {n}"}, "headers": {"If-Match": etag(todo)}}
        return n, api.http.patch(path_of(todo), **options).status_code

    with ThreadPoolExecutor(8) as pool:
        results = list(pool.map(change, range(8)))
    winners = [n for n, status in results if status == 200]
    assert len(winners) == 1, results
    assert all(status == 412 for n, status in results if n not in winners), results
    assert api.get(path_of(todo)).json()["title"] == f"Writer {winners[0]}"


def test_idempotency(api, home):
    path = f"/lists/{home['id']}/todos"
    headers = {"Idempotency-Key": "abc-123"}
    api.post(path, {"title": ""}, status=422, headers=headers)  # failures aren't remembered
    first = api.post(path, {"title": "Once"}, headers=headers)
    api.patch(first.json(), {"title": "Changed since"})
    again = api.post(path, {"title": "Once"}, headers=headers)
    assert again.json() == first.json()
    assert again.headers["ETag"] == first.headers["ETag"]
    assert api.titles(home) == ["Changed since"]

    api.post(path, {"title": "Different"}, status=422, headers=headers)
    api.post(path, {"title": "Twice"}, headers={"Idempotency-Key": "other"})


def test_idempotency_when_racing(api):
    def create(_):
        return api.post("/lists", {"name": "Once"}, headers={"Idempotency-Key": "race"}).json()["id"]

    with ThreadPoolExecutor(6) as pool:
        assert len(set(pool.map(create, range(6)))) == 1
    assert len(api.get("/lists").json()["items"]) == 1


def test_idempotency_keys_belong_to_one_user(api, base_url):
    headers = {"Idempotency-Key": "shared"}
    mine = api.post("/lists", {"name": "Same"}, headers=headers).json()
    theirs = sign_up(base_url).post("/lists", {"name": "Same"}, headers=headers).json()
    assert mine["id"] != theirs["id"]


@pytest.mark.clock
def test_idempotency_keys_expire(api, set_clock):
    headers = {"Idempotency-Key": "daily"}
    ids = []
    for now in ("2030-01-01T00:00:00Z", "2030-01-01T23:59:00Z", "2030-01-02T00:01:00Z"):
        set_clock(now)
        ids.append(api.post("/lists", {"name": "Daily"}, headers=headers).json()["id"])
    assert ids[0] == ids[1] != ids[2]


def test_other_users_items_do_not_exist(api, base_url, home):
    todo = api.todo(home)
    stranger = sign_up(base_url)
    for item in (home, todo):
        stranger.get(path_of(item), status=404)
        stranger.patch(item, {}, status=404)
        stranger.delete(item, status=404)
        stranger.restore(item, status=404)
    stranger.get(f"/lists/{home['id']}/todos", status=404)
    stranger.post(f"/lists/{home['id']}/todos", {"title": "x"}, status=404)
    assert stranger.get("/lists").json()["items"] == []


@pytest.mark.parametrize("missing", ["nope", "0", "00000000-0000-7000-8000-000000000000", "%00"])
def test_unknown_ids(api, missing):
    assert api.http.get(f"/todos/{missing}").status_code in ((400, 404) if missing == "%00" else (404,))
    assert api.http.get(f"/lists/{missing}").status_code in ((400, 404) if missing == "%00" else (404,))
