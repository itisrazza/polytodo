"""Roles, invitations, assignees and the activity log."""

from concurrent.futures import ThreadPoolExecutor

import pytest

from client import codes, etag, path_of, sign_up, unique_email
from conftest import eventually, invitation_token


def members(api, item):
    return {member["user_id"]: member["role"] for member in api.pages(f"/lists/{item['id']}/members")}


def test_invitation(api, base_url, home, mail_to):
    guest = sign_up(base_url)
    invitations = f"/lists/{home['id']}/invitations"
    invitation = api.post(invitations, {"email": guest.user["email"].upper(), "role": "viewer"}).json()
    assert invitation["email"] == guest.user["email"]
    assert api.pages(invitations) == [invitation]

    message = mail_to(guest.user["email"])
    assert "Home" in message["text"]
    token = invitation_token(message)
    assert token not in api.get(invitations).text
    sign_up(base_url).post(f"/invitations/{token}/accept", status=403)
    assert guest.post(f"/invitations/{token}/accept", status=200).json()["role"] == "viewer"
    guest.post(f"/invitations/{token}/accept", status=404)
    assert members(api, home) == {api.user["id"]: "owner", guest.user["id"]: "viewer"}
    assert api.pages(invitations) == []
    assert codes(api.post(invitations, {"email": guest.user["email"], "role": "editor"}, status=422)) == {"email": "taken"}


@pytest.mark.parametrize(
    ("fields", "expected"),
    [
        ({"role": "editor"}, {"email": "required"}),
        ({"email": "nonsense", "role": "editor"}, {"email": "invalid"}),
        ({"email": "a@example.com", "role": "owner"}, {"role": "invalid"}),
    ],
)
def test_invitation_validation(api, home, fields, expected):
    assert codes(api.post(f"/lists/{home['id']}/invitations", fields, status=422)) == expected


def test_revoked_invitation(api, base_url, home, mail_to):
    guest = sign_up(base_url)
    invitations = f"/lists/{home['id']}/invitations"
    invitation = api.post(invitations, {"email": guest.user["email"], "role": "editor"}).json()
    token = invitation_token(mail_to(guest.user["email"]))
    api.request("DELETE", f"{invitations}/{invitation['id']}", status=204)
    guest.post(f"/invitations/{token}/accept", status=404)


@pytest.mark.clock
def test_invitations_expire(base_url, set_clock, mail_to):
    set_clock("2030-01-01T00:00:00Z")
    api, guest, late = sign_up(base_url), sign_up(base_url), sign_up(base_url)
    home = api.list()
    for user in (guest, late):
        api.post(f"/lists/{home['id']}/invitations", {"email": user.user["email"], "role": "editor"})
    set_clock("2030-01-07T23:59:00Z")
    guest.post(f"/invitations/{invitation_token(mail_to(guest.user['email']))}/accept", status=200)
    set_clock("2030-01-08T00:01:00Z")
    late.post(f"/invitations/{invitation_token(mail_to(late.user['email']))}/accept", status=404)


def test_what_each_role_can_do(api, home, join):
    editor, viewer = join(home, "editor"), join(home, "viewer")
    todo = api.todo(home)
    assert viewer.titles(home) == editor.titles(home) == ["Buy milk"]
    assert editor.get(path_of(home)).json()["role"] == "editor"

    viewer.post(f"/lists/{home['id']}/todos", {"title": "x"}, status=403)
    viewer.patch(todo, {"title": "x"}, status=403)
    viewer.patch(home, {"name": "x"}, status=403)
    viewer.delete(todo, status=403)

    todo = editor.patch(todo, {"title": "Buy oat milk"}).json()
    home = editor.patch(home, {"name": "House"}).json()
    editor.delete(todo)
    assert viewer.pages("/trash") == []
    viewer.restore(todo, status=403)
    assert [item["id"] for item in editor.pages("/trash")] == [todo["id"]]
    editor.restore(todo)

    for member in (viewer, editor):
        member.delete(home, status=403)
        member.get(f"/lists/{home['id']}/invitations", status=403)
        member.post(f"/lists/{home['id']}/invitations", {"email": unique_email(), "role": "viewer"}, status=403)
        member.request("DELETE", f"/lists/{home['id']}/members/{api.user['id']}", status=403)
        member.request("PATCH", f"/lists/{home['id']}/members/{member.user['id']}", {"role": "editor"}, status=403)

    api.delete(home)
    editor.restore(home, status=403)
    assert editor.pages("/trash") == []
    api.restore(home)


def test_changing_and_removing_members(api, home, join):
    guest = join(home, "viewer")
    path = f"/lists/{home['id']}/members/{guest.user['id']}"
    assert api.request("PATCH", path, {"role": "editor"}, status=200).json()["role"] == "editor"
    guest.todo(home, "Allowed now")
    assert codes(api.request("PATCH", path, {"role": "owner"}, status=422)) == {"role": "invalid"}
    owner = f"/lists/{home['id']}/members/{api.user['id']}"
    assert codes(api.request("PATCH", owner, {"role": "viewer"}, status=422)) == {"role": "invalid"}
    api.request("DELETE", owner, status=409)

    api.request("DELETE", path, status=204)
    guest.get(path_of(home), status=404)
    assert guest.get("/lists").json()["items"] == []


def test_leaving(api, home, join):
    guest = join(home, "viewer")
    guest.request("DELETE", f"/lists/{home['id']}/members/{guest.user['id']}", status=204)
    assert members(api, home) == {api.user["id"]: "owner"}


def test_assignees(api, base_url, home, join):
    guest = join(home, "viewer")
    mine, theirs = api.todo(home, "Mine", assignee_id=api.user["id"]), api.todo(home, "Theirs")
    theirs = api.patch(theirs, {"assignee_id": guest.user["id"]}).json()
    trashed = api.todo(home, "Trashed", assignee_id=guest.user["id"])
    api.delete(trashed)
    assert api.titles(home, assignee_id=guest.user["id"]) == ["Theirs"]
    stranger = sign_up(base_url).user["id"]
    for assignee in (stranger, "nonsense", 5):
        assert codes(api.patch(mine, {"assignee_id": assignee}, status=422)) == {"assignee_id": "invalid"}

    guest.request("DELETE", f"/lists/{home['id']}/members/{guest.user['id']}", status=204)
    eventually(lambda: api.get(path_of(theirs)).json()["assignee_id"] is None)
    assert api.get(path_of(theirs)).json()["version"] != theirs["version"]
    assert api.titles(home, assignee_id="none") == ["Theirs"]
    assert api.restore(trashed).json()["assignee_id"] is None
    assert api.patch(mine, {"assignee_id": None}).json()["assignee_id"] is None


def test_assigning_someone_who_is_being_removed(api, home, join):
    todos = [api.todo(home, str(n)) for n in range(6)]
    guest = join(home)
    member = f"/lists/{home['id']}/members/{guest.user['id']}"

    def assign(todo):
        options = {"json": {"assignee_id": guest.user["id"]}, "headers": {"If-Match": etag(todo)}}
        return api.http.patch(path_of(todo), **options).status_code

    with ThreadPoolExecutor(7) as pool:
        assigned = pool.map(assign, todos)
        removed = pool.submit(lambda: api.http.delete(member).status_code)
        assert set(assigned) <= {200, 422}
        assert removed.result() == 204
    eventually(lambda: all(todo["assignee_id"] is None for todo in api.pages(f"/lists/{home['id']}/todos")))


def test_activity(api, home, join):
    def log(**params):
        return api.pages(f"/lists/{home['id']}/activity", **params)

    guest = join(home)
    todo = guest.todo(home)
    todo = guest.patch(todo, {"title": "New", "due": {"date": "2030-01-01"}}).json()
    guest.patch(todo, {"title": "x" * 501}, status=422)
    guest.patch(todo, {"title": "Stale"}, status=412, version='"999"')
    guest.patch(todo, {"title": "New"})  # changes nothing
    api.delete(todo)
    api.restore(todo)
    api.patch(home, {"colour": "#000000"})
    entries = log()
    assert [entry["action"] for entry in entries] == [
        "list.updated",
        "todo.restored",
        "todo.deleted",
        "todo.updated",
        "todo.created",
        "member.added",
        "invitation.created",
        "list.created",
    ]
    assert log(limit=3) == entries
    updated = entries[3]
    assert sorted(updated["fields"]) == ["due", "title"]
    assert (updated["actor_id"], updated["actor_name"]) == (guest.user["id"], guest.user["name"])
    assert (updated["subject_id"], updated["source"]) == (todo["id"], "api")
    assert entries[0]["fields"] == ["colour"]
