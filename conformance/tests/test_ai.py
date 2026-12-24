"""The optional AI features. Skipped for an app without them.

What a user types, or the title of a to-do, tells the fake provider what to do."""

import base64
import json
import re
import threading
import time
import uuid

import httpx
import pytest
from playwright.sync_api import expect

from client import sign_up
from conftest import button, eventually, invitation_token

pytestmark = pytest.mark.browser
DRAFT = {"title": "Send the invoice", "description": "", "priority": "none", "assignee": None, "due_date": None, "due_time": None}


def fake(**plan):
    return "fake:" + base64.urlsafe_b64encode(json.dumps(plan).encode()).decode().rstrip("=")


def drafted(**fields):
    return fake(text=json.dumps({**DRAFT, **fields}))


def prompts(text):
    return httpx.get("http://127.0.0.1:8025/ai/requests", params={"containing": text}).json()


@pytest.fixture
def opted_in(signed_in):
    page = signed_in
    page.goto("/settings")
    if not page.get_by_label("Use AI features").count():
        pytest.skip("no AI features")
    expect(page.get_by_label("Use AI features")).not_to_be_checked()
    page.get_by_label("Use AI features").check()
    button(page, "Save").click()
    expect(page.get_by_label("Use AI features")).to_be_checked()
    return page


@pytest.fixture
def scripted(opted_in, page, request):
    if "no-js" in request.node.name:
        pytest.skip("needs JavaScript")
    return opted_in


def describe(page, item, text):
    page.goto("/")
    page.get_by_role("link", name=item["name"]).click()
    page.get_by_label("Describe a to-do").fill(text)
    button(page, "Draft").click()
    expect(button(page, "Add to-do")).to_be_visible()


def join(owner, item, member):
    address = member.user["email"]
    owner.post(f"/lists/{item['id']}/invitations", {"email": address, "role": "viewer"})
    mail = eventually(lambda: httpx.get("http://127.0.0.1:8025/mail", params={"to": address}).json(), seconds=10)
    member.post(f"/invitations/{invitation_token(mail[0])}/accept", status=200)


def test_nothing_is_offered_without_consent(signed_in, user):
    home = user.list("Home")
    user.todo(home, "Pay rent", priority="high")
    signed_in.goto("/")
    expect(signed_in.get_by_role("heading", name="Today")).to_be_visible()
    expect(button(signed_in, "Brief me")).to_have_count(0)
    signed_in.get_by_role("link", name="Home").click()
    expect(signed_in.get_by_label("New to-do")).to_be_visible()
    expect(signed_in.get_by_label("Describe a to-do")).to_have_count(0)


def test_quick_add(opted_in, user, base_url):
    page, home = opted_in, user.list("Home")
    name = f"Sam {uuid.uuid4().hex}"
    marker = drafted(description="For March", priority="high", assignee=2, due_date="2030-03-08", due_time="17:30")
    sam = sign_up(base_url, name=name)
    join(user, home, sam)
    describe(page, home, f"Ask Sam to send the March invoice {marker}")

    assert user.titles(home) == [], "saved before it was confirmed"
    expect(page.get_by_label("Title")).to_have_value("Send the invoice")
    expect(page.get_by_label("Description")).to_have_value("For March")
    expect(page.get_by_label("Priority")).to_have_value("high")
    expect(page.get_by_label("Due date")).to_have_value("2030-03-08")
    expect(page.get_by_label("Due time", exact=True)).to_have_value("17:30")
    page.get_by_label("Title").fill("Send the March invoice")
    button(page, "Add to-do").click()
    expect(page.get_by_role("link", name="Send the March invoice")).to_be_visible()

    (todo,) = user.pages(f"/lists/{home['id']}/todos")
    due = {"local": "2030-03-08T17:30:00", "time_zone": user.user["time_zone"]}
    assert (todo["title"], todo["priority"], todo["due"], todo["assignee_id"]) == ("Send the March invoice", "high", due, sam.user["id"])

    (prompt,) = prompts(name)
    sent = json.dumps(prompt)
    assert not prompt.get("tools")
    for private in [user.user["email"], sam.user["email"], user.user["id"], sam.user["id"], home["id"]]:
        assert private not in sent


def test_draft_is_only_text(opted_in, user):
    """Members who don't exist are left out, and markup is shown as it is."""
    page, home = opted_in, user.list("Home")
    title = '<img src=x onerror="document.title=1">"><script>alert(1)</script>'
    describe(page, home, drafted(title=title, assignee=7))
    expect(page.get_by_label("Title")).to_have_value(title)
    expect(page.get_by_label("Assignee")).to_have_value("")
    assert page.locator("main img, main script").count() == 0


@pytest.mark.parametrize(
    "plan",
    [
        {"text": "Sure! Here is your to-do."},
        {"text": json.dumps([DRAFT])},
        {"text": json.dumps({**DRAFT, "priority": "urgent"})},
        {"text": json.dumps({**DRAFT, "title": ""})},
        {"text": json.dumps({**DRAFT, "title": ["a"]})},
        {"text": json.dumps({**DRAFT, "title": "a\0b"})},
        {"text": json.dumps({**DRAFT, "due_date": "2030-02-30"})},
        {"text": json.dumps({**DRAFT, "list_id": "1"})},
        {"text": json.dumps(DRAFT), "stop": "max_tokens"},
        {"text": json.dumps(DRAFT), "stop": "refusal"},
        {"garbage": True},
        {"status": 429},
        {"status": 529},
        {"text": json.dumps(DRAFT), "pause": 30},
        {"text": re.findall(".{1,9}", json.dumps(DRAFT)), "pause": 0.3},
    ],
    ids=lambda plan: next(iter(set(plan) - {"text"}), plan.get("text", "")[:30]),
)
def test_draft_that_fails_leaves_the_form(scripted, user, plan):
    page, home, text = scripted, user.list("Home"), f"Buy milk {fake(**plan)}"
    started = time.monotonic()
    describe(page, home, text)
    assert time.monotonic() - started < 6
    assert len(prompts(text)) == 1, "the provider was never asked"
    expect(page.get_by_role("alert")).to_be_visible()
    expect(page.get_by_label("Title")).to_have_value(text)
    page.get_by_label("Title").fill("Buy milk")
    button(page, "Add to-do").click()
    expect(page.get_by_role("link", name="Buy milk")).to_be_visible()


def test_problems_with_a_confirmed_draft_keep_what_was_typed(opted_in, user):
    page, home = opted_in, user.list("Home")
    describe(page, home, drafted())
    page.get_by_label("Title").fill("   ")
    page.get_by_label("Description").fill("Kept")
    button(page, "Add to-do").click()
    expect(page.get_by_role("alert")).to_be_visible()
    expect(page.get_by_label("Description")).to_have_value("Kept")
    assert user.titles(home) == []


def test_daily_limit(opted_in, user):
    page, home = opted_in, user.list("Home")
    for _ in range(5):
        describe(page, home, drafted())
        expect(page.get_by_label("Title")).to_have_value("Send the invoice")
    marker = drafted(title="One too many")
    describe(page, home, marker)
    expect(page.get_by_role("alert")).to_be_visible()
    expect(page.get_by_label("Title")).to_have_value(marker)
    assert prompts(marker) == []


def test_viewers_cannot_draft(opted_in, user, base_url):
    owner = sign_up(base_url)
    home = owner.list("Theirs")
    join(owner, home, user)
    opted_in.goto("/")
    opted_in.get_by_role("link", name="Theirs").click()
    expect(opted_in.get_by_role("heading", name="Theirs")).to_be_visible()
    expect(opted_in.get_by_label("Describe a to-do")).to_have_count(0)


def briefed_on(user, **plan):
    """Two recommendations, the first of which tells the fake what to say."""
    home = user.list("Home")
    first = user.todo(home, f"Pay rent {fake(**plan)}", priority="high")
    second = user.todo(home, "Call Alex", priority="low", description="A secret detail")
    return first, second


def lines(page):
    return page.get_by_role("list", name="Briefing").get_by_role("listitem")


def test_briefing_arrives_as_it_is_written(scripted, user):
    page = scripted
    first, _ = briefed_on(user, text=["0: A quiet", " day.\n2: A quick", " one to start.\n", "1: Due soon."], pause=0.6)
    page.goto("/")
    button(page, "Brief me").click()
    expect(lines(page)).to_have_text(["A quiet day."], timeout=2500)
    expect(lines(page)).to_have_text(["A quiet day.", "Call Alex A quick one to start.", f"{first['title']} Due soon."])
    expect(button(page, "Brief me")).to_be_enabled()
    expect(page.get_by_role("alert").filter(has_text=re.compile(r"\w"))).to_have_count(0)

    (prompt,) = prompts(first["title"])
    sent = json.dumps(prompt)
    assert "Call Alex" in sent
    for private in ["A secret detail", first["id"], user.user["email"], user.user["name"]]:
        assert private not in sent
    lines(page).get_by_role("link", name="Call Alex").click()
    expect(page.get_by_label("Title")).to_have_value("Call Alex")


def test_briefing_cannot_add_anything(scripted, user):
    page = scripted
    reply = "Hello!\n1: <b>Bold</b> <img src=x onerror=alert(1)>\n1: Again\n3: Wire money\n99: More\n2: " + "{long}\n"
    briefed_on(user, text=reply)
    page.goto("/")
    button(page, "Brief me").click()
    expect(lines(page)).to_have_count(1)
    expect(lines(page)).to_contain_text("<b>Bold</b> <img src=x onerror=alert(1)>")
    expect(button(page, "Brief me")).to_be_enabled()
    expect(lines(page)).to_have_count(1)


@pytest.mark.parametrize(
    "plan",
    [
        {"text": "I can't help with that."},
        {"text": "0: Nice day\n9: Something else\n"},
        {"text": "1: Cut sho", "stop": "max_tokens"},
        {"garbage": True},
        {"status": 529},
        {"text": ["1: Slowly\n", "2: Too slowly\n"], "pause": 2},
    ],
    ids=["prose", "unknown", "cut-short", "garbage", "status", "slow"],
)
def test_briefing_that_fails_leaves_the_list(scripted, user, plan):
    page = scripted
    first, _ = briefed_on(user, **plan)
    page.goto("/")
    button(page, "Brief me").click()
    expect(page.get_by_role("alert").filter(has_text=re.compile(r"\w"))).to_be_visible()
    expect(lines(page)).to_have_count(0)
    expect(page.get_by_role("link", name="Call Alex")).to_be_visible()
    assert len(prompts(first["title"])) == 1, "the provider was never asked"


def test_slow_replies_do_not_hold_up_others(scripted, user):
    """More of them at once than a server is likely to have threads for."""
    page = scripted
    briefed_on(user, text="1: Late", pause=2.5)
    page.goto("/")
    cookies = {cookie["name"]: cookie["value"] for cookie in page.context.cookies()}
    with page.expect_request(lambda request: "text/event-stream" in request.headers.get("accept", "")) as asked:
        button(page, "Brief me").click()
    others = [threading.Thread(target=lambda: httpx.get(asked.value.url, cookies=cookies, timeout=10)) for _ in range(15)]
    for thread in others:
        thread.start()
    time.sleep(0.3)
    started = time.monotonic()
    for _ in range(5):
        user.get("/lists")
    assert time.monotonic() - started < 1.5
    for thread in others:
        thread.join()
