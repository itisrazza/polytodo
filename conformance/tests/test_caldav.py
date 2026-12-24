"""CalDAV: first with an ordinary client library, then the details by hand."""

import re
import uuid
import xml.etree.ElementTree as ET

import caldav
import httpx
import icalendar
import pytest

from client import PASSWORD, sign_up

D, C = "{DAV:}", "{urn:ietf:params:xml:ns:caldav}"
NAMESPACES = 'xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav" xmlns:cs="http://calendarserver.org/ns/"'


class Dav:
    def __init__(self, api):
        password = api.post("/me/app-passwords", {"name": "Phone"}).json()["password"]
        self.password = password
        self.http = httpx.Client(base_url=api.base_url, auth=(api.user["email"], password), timeout=20)
        self.base_url = api.base_url

    def request(self, method, path, body=None, *, status, **headers):
        headers = {name.replace("_", "-"): value for name, value in headers.items()}
        response = self.http.request(method, path, content=body, headers=headers)
        assert response.status_code == status, f"{method} {path}: {response.status_code} {response.text[:800]}"
        return response

    def xml(self, method, path, body, *, status=207, **headers):
        return ET.fromstring(self.request(method, path, body, status=status, **headers).content)

    def propfind(self, path, *names, depth="0"):
        props = "".join(f"<{name}/>" for name in names)
        body = f"<d:propfind {NAMESPACES}><d:prop>{props}</d:prop></d:propfind>"
        return self.xml("PROPFIND", path, body, Depth=depth)

    def follow(self, path, name):
        return self.propfind(path, name).find(f".//{D}prop/*/{D}href").text

    def collection(self, item):
        """A list's address, found the way a client would."""
        well_known = httpx.request("PROPFIND", f"{self.base_url}/.well-known/caldav")
        assert well_known.status_code in (301, 302, 307, 308)
        root = httpx.URL(self.base_url).join(well_known.headers["Location"]).path
        home = self.follow(self.follow(root, "d:current-user-principal"), "c:calendar-home-set")
        found = {
            response.findtext(f".//{D}displayname"): response.findtext(f"{D}href")
            for response in self.propfind(home, "d:displayname", "d:resourcetype", depth="1").iter(f"{D}response")
            if response.find(f".//{D}resourcetype/{C}calendar") is not None
        }
        return found[item["name"]]

    def put(self, path, text, *, status=201, **headers):
        return self.request("PUT", path, text, status=status, Content_Type="text/calendar; charset=utf-8", **headers)

    def query(self, path, conditions):
        body = f"""<c:calendar-query {NAMESPACES}><d:prop><d:getetag/><c:calendar-data/></d:prop>
          <c:filter><c:comp-filter name="VCALENDAR"><c:comp-filter name="VTODO">{conditions}</c:comp-filter></c:comp-filter></c:filter>
        </c:calendar-query>"""
        data = self.xml("REPORT", path, body, Depth="1").iter(f"{C}calendar-data")
        return sorted(str(todo_in(node.text)["SUMMARY"]) for node in data)

    def sync(self, path, token="", limit=None, status=207):
        limit = f"<d:limit><d:nresults>{limit}</d:nresults></d:limit>" if limit else ""
        body = f"""<d:sync-collection {NAMESPACES}><d:sync-token>{token}</d:sync-token>
          <d:sync-level>1</d:sync-level>{limit}<d:prop><d:getetag/></d:prop></d:sync-collection>"""
        result = self.xml("REPORT", path, body, status=status)
        changed, deleted, more = {}, [], False
        for response in result.iter(f"{D}response"):
            href, code = response.findtext(f"{D}href"), response.findtext(f"{D}status") or ""
            if "404" in code:
                deleted.append(href)
            elif "507" in code:
                more = True
            else:
                changed[href] = response.findtext(f".//{D}getetag")
        return result.findtext(f"{D}sync-token"), changed, deleted, more


def todo_in(text):
    (todo,) = icalendar.Calendar.from_ical(text).walk("VTODO")
    return todo


def vtodo(*lines, uid=None, summary="Buy milk"):
    lines = [f"UID:{uid or uuid.uuid4()}", "DTSTAMP:20260101T000000Z", f"SUMMARY:{summary}", *lines]
    body = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Test//EN", "BEGIN:VTODO", *lines, "END:VTODO", "END:VCALENDAR"]
    return "\r\n".join(body) + "\r\n"


def precondition(response):
    return ET.fromstring(response.content)[0].tag


@pytest.fixture
def dav(api):
    return Dav(api)


@pytest.fixture
def path(dav, home):
    return dav.collection(home)


def only_todo(api, home):
    (todo,) = api.pages(f"/lists/{home['id']}/todos")
    return todo


def test_with_a_client_library(api, dav, home):
    api.todo(home, "From the app", due={"date": "2030-01-01"}, priority="high")
    with caldav.DAVClient(url=f"{api.base_url}/dav/", username=api.user["email"], password=dav.password) as client:
        (calendar,) = client.principal().calendars()
        assert calendar.get_supported_components() == ["VTODO"]
        (todo,) = calendar.todos()
        component = todo.icalendar_component
        assert (str(component["SUMMARY"]), component["PRIORITY"]) == ("From the app", 1)
        component["SUMMARY"] = "Changed by the client"
        todo.save()

        calendar.save_todo(summary="From the client", ical_fragment="PRIORITY:9")
        objects = calendar.objects_by_sync_token(load_objects=True)
        assert len(list(objects)) == 2
        todo.delete()
        assert api.titles(home) == ["From the client"]


def test_authentication(api, dav, home, path):
    email = api.user["email"]
    for auth in (None, (email, PASSWORD), (email, api.token), ("other@example.com", dav.password)):
        response = httpx.request("PROPFIND", f"{api.base_url}{path}", auth=auth, headers={"Depth": "0"})
        assert response.status_code == 401
        assert response.headers["WWW-Authenticate"].startswith("Basic")
    assert httpx.get(f"{api.base_url}/api/v1/me", headers={"Authorization": f"Bearer {dav.password}"}).status_code == 401

    (item,) = api.pages("/me/app-passwords")
    api.request("DELETE", f"/me/app-passwords/{item['id']}", status=204)
    dav.request("PROPFIND", path, status=401, Depth="0")


def test_options(dav, path):
    response = dav.request("OPTIONS", path, status=200)
    assert "calendar-access" in response.headers["DAV"]
    assert {"PROPFIND", "REPORT", "PUT"} <= {method.strip() for method in response.headers["Allow"].split(",")}


def test_propfind(api, dav, home, path):
    result = dav.propfind(path, "d:displayname", "d:sync-token", "c:supported-calendar-component-set", "d:nonsense")
    ok, missing = result.iter(f"{D}propstat")
    assert "200" in ok.findtext(f"{D}status") and ok.findtext(f".//{D}displayname") == "Home"
    assert [comp.get("name") for comp in ok.iter(f"{C}comp")] == ["VTODO"]
    assert "404" in missing.findtext(f"{D}status") and missing.find(f".//{D}nonsense") is not None
    dav.request("PROPFIND", path, status=403, Depth="infinity")
    dav.request("PROPFIND", path, "<d:propfind", status=400, Depth="0")
    assert len(dav.xml("PROPFIND", path, None, Depth="0")) == 1  # everything, without a body


@pytest.mark.parametrize("encoding", ["utf-8", "utf-16"])
def test_document_types_are_refused(dav, path, encoding):
    body = f"""<?xml version="1.0" encoding="{encoding}"?><!DOCTYPE d [<!ENTITY e SYSTEM "file:///etc/hostname">]>
      <d:propfind {NAMESPACES}><d:prop><d:displayname/>&e;</d:prop></d:propfind>"""
    dav.request("PROPFIND", path, body.encode(encoding), status=400, Depth="0")


def test_fields_from_a_client(api, dav, home, path):
    lines = [
        "DESCRIPTION:Two\\nlines\\, and a \\\\ and\\; more",
        "DUE;TZID=America/New_York:20300601T093000",
        "PRIORITY:3",
        "STATUS:IN-PROCESS",
        f"ATTENDEE;CN=Me:MAILTO:{api.user['email'].upper()}",
    ]
    dav.put(f"{path}one.ics", vtodo(*lines))
    todo = only_todo(api, home)
    assert todo["title"] == "Buy milk"
    assert todo["description"] == "Two\nlines, and a \\ and; more"
    assert todo["due"] == {"local": "2030-06-01T09:30:00", "time_zone": "America/New_York"}
    assert (todo["priority"], todo["status"], todo["assignee_id"]) == ("high", "in_progress", api.user["id"])
    entry = api.pages(f"/lists/{home['id']}/activity")[0]
    assert (entry["action"], entry["source"]) == ("todo.created", "caldav")

    # A missing property clears its field.
    uid = re.search("UID:(.*)\r", dav.request("GET", f"{path}one.ics", status=200).text)[1]
    dav.put(f"{path}one.ics", vtodo("STATUS:COMPLETED", "COMPLETED:20260102T030405Z", uid=uid), status=204)
    todo = only_todo(api, home)
    assert (todo["description"], todo["due"], todo["priority"], todo["assignee_id"]) == ("", None, "none", None)
    assert (todo["status"], todo["completed_at"]) == ("done", "2026-01-02T03:04:05.000Z")


@pytest.mark.parametrize(
    ("lines", "due"),
    [
        (["DUE;VALUE=DATE:20300601"], {"date": "2030-06-01"}),
        (["DUE:20300601T093000Z"], {"local": "2030-06-01T09:30:00", "time_zone": "UTC"}),
        (["DUE:20300601T093000"], {"local": "2030-06-01T09:30:00", "time_zone": "Asia/Tokyo"}),
        (["DUE;TZID=/vendor/2030/Europe/Paris:20300601T093000"], {"local": "2030-06-01T09:30:00", "time_zone": "Europe/Paris"}),
        (["DTSTART;VALUE=DATE:20300601", "DURATION:P2D"], {"date": "2030-06-03"}),
    ],
)
def test_ways_to_be_due(base_url, lines, due):
    api = sign_up(base_url, time_zone="Asia/Tokyo")
    home, dav = api.list("Home"), Dav(api)
    dav.put(f"{dav.collection(home)}x.ics", vtodo(*lines))
    assert only_todo(api, home)["due"] == due


def test_fields_from_the_app(api, dav, home, path):
    title = "Ünïcode 🎉 that; needs, escaping \\ and is long enough to be folded over lines"
    api.todo(
        home,
        title,
        description="One\nTwo",
        due={"local": "2030-06-01T09:30:00", "time_zone": "America/New_York"},
        priority="low",
        assignee_id=api.user["id"],
    )
    (href,) = dav.sync(path)[1]
    response = dav.request("GET", href, status=200)
    assert response.headers["Content-Type"].startswith("text/calendar")
    assert response.headers["ETag"] == dav.sync(path)[1][href]
    assert all(len(line) <= 75 for line in response.content.split(b"\r\n"))
    todo = todo_in(response.text)
    assert (str(todo["SUMMARY"]), str(todo["DESCRIPTION"])) == (title, "One\nTwo")
    assert (todo["PRIORITY"], str(todo["STATUS"])) == (9, "NEEDS-ACTION")
    assert str(todo["ATTENDEE"]).lower() == f"mailto:{api.user['email']}"
    assert todo["DUE"].dt.isoformat() == "2030-06-01T09:30:00-04:00"
    (zone,) = icalendar.Calendar.from_ical(response.text).walk("VTIMEZONE")
    assert zone["TZID"] == "America/New_York"
    assert zone.to_tz().utcoffset(todo["DUE"].dt.replace(tzinfo=None)).total_seconds() == -4 * 3600


def test_unknown_data_survives_edits_in_the_app(api, dav, home, path):
    extra = [
        "PRIORITY:3",
        "CATEGORIES:Errands,Food",
        "X-CUSTOM;X-PARAM=\"a;b\":kept: as is",
        "ATTENDEE;CN=Stranger:mailto:stranger@example.com",
        "BEGIN:VALARM",
        "ACTION:DISPLAY",
        "TRIGGER:-PT15M",
        "END:VALARM",
    ]
    sent = vtodo("DUE;VALUE=DATE:20300601", *extra)
    etag = dav.put(f"{path}a b.ics", sent).headers.get("ETag")
    stored = dav.request("GET", f"{path}a%20b.ics", status=200)
    for line in extra:
        assert line in stored.text
    if etag:
        assert (stored.text, stored.headers["ETag"]) == (sent, etag)

    todo = only_todo(api, home)
    assert todo["assignee_id"] is None
    todo = api.patch(todo, {"title": "Renamed", "due": {"date": "2030-07-01"}, "assignee_id": api.user["id"]}).json()
    edited = dav.request("GET", f"{path}a%20b.ics", status=200)
    assert edited.headers["ETag"] != stored.headers["ETag"]
    for line in extra:
        assert line in edited.text
    result = todo_in(edited.text)
    assert (str(result["SUMMARY"]), result["DUE"].dt.isoformat()) == ("Renamed", "2030-07-01")
    assert len(result["ATTENDEE"]) == 2

    api.patch(todo, {"priority": "low", "assignee_id": None})
    result = todo_in(dav.request("GET", f"{path}a%20b.ics", status=200).text)
    assert result["PRIORITY"] == 9
    assert str(result["ATTENDEE"]) == "mailto:stranger@example.com"


def test_conditional_writes(api, dav, path):
    href, first = f"{path}one.ics", vtodo(uid="one")
    dav.put(href, first, If_None_Match="*")
    dav.put(href, first, status=412, If_None_Match="*")
    dav.put(f"{path}two.ics", vtodo(), status=412, If_Match='"x"')
    etag = dav.request("GET", href, status=200).headers["ETag"]
    dav.put(href, vtodo(uid="one", summary="Second"), status=204, If_Match=etag)
    dav.put(href, vtodo(uid="one", summary="Third"), status=412, If_Match=etag)
    dav.request("DELETE", href, status=412, If_Match=etag)
    dav.request("DELETE", href, status=204)
    dav.request("DELETE", href, status=404)
    dav.request("GET", href, status=404)


def test_a_recreated_todo_has_a_new_etag(dav, path):
    href, text = f"{path}one.ics", vtodo(uid="one")
    dav.put(href, text)
    old = dav.request("GET", href, status=200).headers["ETag"]
    dav.request("DELETE", href, status=204)
    dav.put(href, text)
    assert dav.request("GET", href, status=200).headers["ETag"] != old


def test_refused_data(dav, path):
    def refused(text, **headers):
        return precondition(dav.put(f"{path}bad.ics", text, status=403, **headers))

    event = vtodo().replace("VTODO", "VEVENT")
    assert refused("nonsense") == f"{C}valid-calendar-data"
    assert refused(vtodo("DUE:tomorrow")) == f"{C}valid-calendar-data"
    assert refused(event) == f"{C}supported-calendar-component"
    assert refused(vtodo().replace("UID", "X-UID")) == f"{C}valid-calendar-object-resource"
    dav.put(f"{path}one.ics", vtodo(uid="one"))
    assert precondition(dav.put(f"{path}two.ics", vtodo(uid="one"), status=403)) == f"{C}no-uid-conflict"


def test_roles(api, base_url, dav, home, join, path):
    dav.put(f"{path}one.ics", vtodo(uid="one"))
    viewer = Dav(join(home, "viewer"))
    theirs = viewer.collection(home)
    result = viewer.propfind(theirs, "d:current-user-privilege-set")
    privileges = {node[0].tag for node in result.iter(f"{D}privilege")}
    assert f"{D}read" in privileges and f"{D}write" not in privileges
    viewer.request("GET", f"{theirs}one.ics", status=200)
    viewer.put(f"{theirs}one.ics", vtodo(uid="one"), status=403)
    viewer.request("DELETE", f"{theirs}one.ics", status=403)

    stranger = Dav(sign_up(base_url))
    stranger.request("PROPFIND", path, status=404, Depth="0")
    stranger.request("GET", f"{path}one.ics", status=404)


def test_queries(api, dav, home, path):
    dav.put(f"{path}1.ics", vtodo("DUE;VALUE=DATE:20300110", summary="January"))
    dav.put(f"{path}2.ics", vtodo("DUE:20300210T120000Z", "STATUS:COMPLETED", "COMPLETED:20300201T000000Z", summary="February"))
    dav.put(f"{path}3.ics", vtodo("DTSTART;VALUE=DATE:20300110", "DUE;VALUE=DATE:20300110", "RRULE:FREQ=MONTHLY", summary="Monthly"))
    dav.put(f"{path}4.ics", vtodo("BEGIN:VALARM", "ACTION:DISPLAY", "TRIGGER:-PT15M", "END:VALARM", summary="Alarm"))
    assert dav.query(path, "") == ["Alarm", "February", "January", "Monthly"]
    assert dav.query(path, '<c:prop-filter name="COMPLETED"><c:is-not-defined/></c:prop-filter>') == ["Alarm", "January", "Monthly"]
    assert dav.query(path, '<c:prop-filter name="SUMMARY"><c:text-match>UARY</c:text-match></c:prop-filter>') == ["February", "January"]
    assert dav.query(path, '<c:comp-filter name="VALARM"/>') == ["Alarm"]
    found = dav.query(path, '<c:time-range start="20300201T000000Z" end="20300301T000000Z"/>')
    assert [name for name in found if name != "Alarm"] == ["February", "Monthly"]


def test_multiget(dav, path):
    dav.put(f"{path}one.ics", vtodo(summary="One"))
    body = f"""<c:calendar-multiget {NAMESPACES}><d:prop><d:getetag/><c:calendar-data/></d:prop>
      <d:href>{path}one.ics</d:href><d:href>{path}missing.ics</d:href></c:calendar-multiget>"""
    found, missing = dav.xml("REPORT", path, body, Depth="0").iter(f"{D}response")
    assert "SUMMARY:One" in found.findtext(f".//{C}calendar-data")
    assert (missing.findtext(f"{D}href"), "404" in missing.findtext(f"{D}status")) == (f"{path}missing.ics", True)


def test_sync(api, dav, home, path):
    for name in ("one", "two", "three"):
        dav.put(f"{path}{name}.ics", vtodo(uid=name))
    token, changed, deleted, _ = dav.sync(path)
    assert (set(changed), deleted) == ({f"{path}{name}.ics" for name in ("one", "two", "three")}, [])
    assert dav.sync(path, token)[1:3] == ({}, [])

    todos = {todo["id"]: todo for todo in api.pages(f"/lists/{home['id']}/todos")}
    dav.put(f"{path}one.ics", vtodo(uid="one", summary="First"), status=204)
    first = next(todo for todo in api.pages(f"/lists/{home['id']}/todos") if todo["title"] == "First")
    api.patch(first, {"title": "Changed in the app"})
    dav.request("DELETE", f"{path}two.ics", status=204)
    newer, changed, deleted, _ = dav.sync(path, token)
    assert (list(changed), deleted) == ([f"{path}one.ics"], [f"{path}two.ics"])

    # Restoring is a change like any other.
    gone = next(item for item in api.pages("/trash") if item["id"] in todos)
    api.restore(gone)
    assert list(dav.sync(path, newer)[1]) == [f"{path}two.ics"]
    assert dav.sync(path, "nonsense", status=403)[0] is None


def test_sync_in_parts(dav, path):
    for n in range(5):
        dav.put(f"{path}{n}.ics", vtodo())
    seen, token, more = set(), "", True
    while more:
        token, changed, _, more = dav.sync(path, token, limit=2)
        assert 1 <= len(changed) <= 2
        seen |= set(changed)
    assert len(seen) == 5


def test_reusing_a_deleted_name(api, dav, home, path):
    href = f"{path}one.ics"
    dav.put(href, vtodo(uid="one", summary="Old"))
    old = only_todo(api, home)
    token = dav.sync(path)[0]
    dav.request("DELETE", href, status=204)
    dav.put(href, vtodo(uid="one", summary="New"))
    assert [list(part) for part in dav.sync(path, token)[1:3]] == [[href], []]
    api.restore(old, status=409)  # its UID is in use

    dav.put(href, vtodo(uid="one", summary="Newer"), status=204)
    api.delete(only_todo(api, home))
    api.restore(old)
    assert api.titles(home) == ["Old"]


def test_recurring_todos_belong_to_the_client(api, dav, home, path):
    rule = "RRULE:FREQ=WEEKLY;BYDAY=MO"
    lines = ["DTSTART;VALUE=DATE:20300107", "DUE;VALUE=DATE:20300107", rule]
    dav.put(f"{path}one.ics", vtodo(*lines, "STATUS:COMPLETED", uid="one"))
    todo = only_todo(api, home)
    assert (todo["status"], todo["due"], todo["recurrence"]) == ("done", {"date": "2030-01-07"}, rule[6:])

    dav.put(f"{path}one.ics", vtodo(*lines, uid="one"), status=204)
    todo = api.patch(only_todo(api, home), {"status": "done"}).json()
    assert (todo["status"], todo["due"]) == ("open", {"date": "2030-01-14"})
    result = todo_in(dav.request("GET", f"{path}one.ics", status=200).text)
    assert (result["DUE"].dt.isoformat(), result["DTSTART"].dt.isoformat()) == ("2030-01-14", "2030-01-14")


def test_count_shrinks_as_occurrences_are_used(api, dav, home, path):
    todo = api.todo(home, due={"date": "2050-01-01"}, recurrence="FREQ=DAILY;COUNT=5")
    (href,) = dav.sync(path)[1]
    assert todo_in(dav.request("GET", href, status=200).text)["RRULE"]["COUNT"] == [5]
    api.patch(todo, {"status": "done"})
    result = todo_in(dav.request("GET", href, status=200).text)
    assert (result["RRULE"]["COUNT"], result["DUE"].dt.isoformat()) == ([4], "2050-01-02")


def test_unsupported_rules_are_kept(api, dav, home, path):
    dav.put(f"{path}one.ics", vtodo("DTSTART:20300107T090000Z", "DUE:20300107T100000Z", "RRULE:FREQ=HOURLY;BYHOUR=9,17"))
    todo = only_todo(api, home)
    assert todo["recurrence"] == "FREQ=HOURLY;BYHOUR=9,17"
    api.patch(todo, {"title": "Renamed"})
    text = dav.request("GET", f"{path}one.ics", status=200).text
    assert "RRULE:FREQ=HOURLY;BYHOUR=9,17" in text and "DTSTART:20300107T090000Z" in text


def test_changed_occurrences_are_kept(api, dav, home, path):
    main = vtodo("DTSTART;VALUE=DATE:20300107", "DUE;VALUE=DATE:20300107", "RRULE:FREQ=DAILY", uid="one", summary="Main")
    changed = vtodo("RECURRENCE-ID;VALUE=DATE:20300108", uid="one", summary="Different")
    changed = changed[changed.index("BEGIN:VTODO") : changed.index("END:VCALENDAR")]
    text = main.replace("BEGIN:VTODO", f"{changed}BEGIN:VTODO", 1)
    dav.put(f"{path}one.ics", text)
    todo = only_todo(api, home)
    assert todo["title"] == "Main"
    api.patch(todo, {"title": "Main two"})
    stored = dav.request("GET", f"{path}one.ics", status=200).text
    assert "SUMMARY:Different" in stored and "SUMMARY:Main two" in stored


def test_deleted_lists_disappear(api, dav, home, path):
    api.delete(home)
    dav.request("PROPFIND", path, status=404, Depth="0")
    assert api.restore(home)
    dav.request("PROPFIND", path, status=207, Depth="0")


def test_path_of_unknown_things(dav, path):
    dav.request("GET", f"{path}none.ics", status=404)
    dav.request("PROPFIND", "/dav/nothing/here", status=404, Depth="0")
    dav.request("MKCALENDAR", f"{path}new/", status=405)
