import os

import httpx
import pytest

from client import codes


def download(api, attachment):
    return api.get(f"/attachments/{attachment['id']}")


def test_round_trip(api, home):
    todo = api.todo(home)
    data = os.urandom(200_000)
    item = api.attach(todo, "a picture.png", data, "image/png").json()
    assert (item["name"], item["media_type"], item["size"], item["todo_id"]) == ("a picture.png", "image/png", len(data), todo["id"])
    response = download(api, item)
    assert response.content == data
    assert response.headers["Content-Disposition"].startswith("attachment")
    assert response.headers["Content-Type"] == "image/png"
    assert api.pages(f"/todos/{todo['id']}/attachments") == [item]
    assert api.get(f"/todos/{todo['id']}").json()["version"] == todo["version"]

    api.request("DELETE", f"/attachments/{item['id']}", status=204)
    api.get(f"/attachments/{item['id']}", status=404)
    actions = [entry["action"] for entry in api.pages(f"/lists/{home['id']}/activity")]
    assert actions[:2] == ["attachment.removed", "attachment.added"]


@pytest.mark.parametrize(
    ("name", "media_type"),
    [("page.html", "text/html"), ("Ünïcode 🎉.svg", "image/svg+xml"), ('a"b;c.txt', "text/plain"), ("odd", "nonsense")],
)
def test_nothing_is_shown_in_the_browser(api, home, name, media_type):
    item = api.attach(api.todo(home), name, b"<script>alert(1)</script>", media_type).json()
    response = download(api, item)
    assert response.headers["Content-Disposition"].startswith("attachment")
    assert response.headers["X-Content-Type-Options"] == "nosniff"
    assert response.content == b"<script>alert(1)</script>"


def test_empty_and_awkward_files(api, home):
    todo = api.todo(home)
    assert download(api, api.attach(todo, "empty.txt", b"").json()).content == b""
    assert download(api, api.attach(todo, "nulls", b"\0%00\0").json()).content == b"\0%00\0"
    path = f"/todos/{todo['id']}/attachments"
    assert codes(api.request("POST", path, status=422, data={"file": "text"}, files={"x": b""})) == {"file": "required"}


def test_limits(api, home):
    todo = api.todo(home)
    size = 25 * 1024 * 1024
    item = api.attach(todo, "largest", b"x" * size).json()
    assert item["size"] == len(download(api, item).content) == size
    api.attach(todo, "too large", b"x" * (size + 1), status=413)
    for _ in range(9):
        api.attach(todo)
    api.attach(todo, status=409)
    assert len(api.pages(f"/todos/{todo['id']}/attachments", limit=3)) == 10


def test_roles(api, base_url, home, join):
    todo = api.todo(home)
    item = api.attach(todo).json()
    viewer, editor = join(home, "viewer"), join(home, "editor")
    outsider = join(api.list("Another"), "editor")
    assert download(viewer, item).content == b"hello"
    viewer.attach(todo, status=403)
    viewer.request("DELETE", f"/attachments/{item['id']}", status=403)
    outsider.get(f"/attachments/{item['id']}", status=404)
    outsider.attach(todo, status=404)
    outsider.request("DELETE", f"/attachments/{item['id']}", status=404)
    assert httpx.get(f"{base_url}/api/v1/attachments/{item['id']}").status_code == 401
    editor.request("DELETE", f"/attachments/{item['id']}", status=204)


def test_deleted_todos_keep_their_files(api, home):
    todo = api.todo(home)
    item = api.attach(todo).json()
    api.delete(todo)
    api.get(f"/attachments/{item['id']}", status=404)
    api.restore(todo)
    assert download(api, item).content == b"hello"
