"""The HTML UI, through a real browser. Names come from spec/ui.md."""

import os
import re

import httpx
import pytest
from playwright.sync_api import expect, sync_playwright

from client import PASSWORD, sign_up, unique_email

pytestmark = pytest.mark.browser


@pytest.fixture(scope="module")
def browser():
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(executable_path=os.environ.get("CHROMIUM_PATH"))
        yield browser
        browser.close()


@pytest.fixture(params=[True, False], ids=["js", "no-js"])
def page(request, browser, base_url):
    context = browser.new_context(base_url=base_url, java_script_enabled=request.param)
    context.set_default_timeout(10_000)
    page = context.new_page()
    problems = []
    page.on("console", lambda message: message.type == "error" and problems.append(message.text))
    page.on("pageerror", lambda error: problems.append(str(error)))
    yield page
    context.close()
    # Browsers log failed form submissions, which some tests cause on purpose.
    assert [p for p in problems if "Failed to load resource" not in p] == []


@pytest.fixture
def user(base_url):
    return sign_up(base_url)


def button(page, name):
    return page.get_by_role("button", name=name, exact=True)


def sign_in(page, email, password=PASSWORD):
    page.get_by_label("Email").fill(email)
    page.get_by_label("Password").fill(password)
    button(page, "Sign in").click()


@pytest.fixture
def signed_in(page, user):
    page.goto("/sign-in")
    sign_in(page, user.user["email"])
    expect(page.get_by_role("heading", name="Lists")).to_be_visible()
    return page


def test_from_sign_up_to_sign_out(page):
    page.goto("/sign-up")
    page.get_by_label("Name").fill("Sam")
    page.get_by_label("Email").fill(unique_email())
    page.get_by_label("Password").fill(PASSWORD)
    button(page, "Create account").click()

    page.get_by_label("List name").fill("Home & <garden>")
    button(page, "Create list").click()
    expect(page.get_by_role("heading", name="Home & <garden>")).to_be_visible()
    page.get_by_label("New to-do").fill("Water plants")
    button(page, "Add to-do").click()

    button(page, "Complete Water plants").click()
    button(page, "Reopen Water plants").click()
    expect(button(page, "Complete Water plants")).to_be_visible()

    button(page, "Sign out").click()
    expect(button(page, "Sign in")).to_be_visible()
    page.goto("/")
    expect(button(page, "Sign in")).to_be_visible()


def test_wrong_password(page, user):
    page.goto("/sign-in")
    sign_in(page, user.user["email"], "wrong password")
    expect(page.get_by_role("alert")).to_be_visible()


def test_returns_to_the_page_after_signing_in(page, user):
    page.goto("/trash")
    sign_in(page, user.user["email"])
    expect(page).to_have_url(re.compile("/trash$"))


def test_editing_a_todo(signed_in, user):
    page, home = signed_in, user.list("Home")
    user.todo(home, "Call")
    page.reload()
    page.get_by_role("link", name="Home", exact=True).click()
    page.get_by_role("link", name="Call", exact=True).click()
    page.get_by_label("Title").fill("Call Alex")
    page.get_by_label("Description").fill("About the trip")
    page.get_by_label("Status").select_option("In progress")
    page.get_by_label("Priority").select_option("High")
    page.get_by_label("Due date").fill("2030-05-01")
    page.get_by_label("Due time", exact=True).fill("09:30")
    page.get_by_label("Due time zone").select_option("Asia/Tokyo")
    button(page, "Save").click()
    expect(page.get_by_role("link", name="Call Alex", exact=True)).to_be_visible()

    (todo,) = user.pages(f"/lists/{home['id']}/todos")
    assert todo["due"] == {"local": "2030-05-01T09:30:00", "time_zone": "Asia/Tokyo"}
    assert (todo["description"], todo["status"], todo["priority"]) == ("About the trip", "in_progress", "high")


def test_a_stale_edit_is_refused_but_kept_on_screen(signed_in, user):
    page, home = signed_in, user.list("Home")
    todo = user.todo(home, "Original")
    page.reload()
    page.get_by_role("link", name="Home", exact=True).click()
    page.get_by_role("link", name="Original", exact=True).click()
    user.patch(todo, {"title": "Changed elsewhere"})
    page.get_by_label("Title").fill("My version")
    for _ in range(2):  # saving again must not get past the check
        button(page, "Save").click()
        expect(page.get_by_role("alert")).to_be_visible()
        expect(page.get_by_label("Title")).to_have_value("My version")
    assert user.titles(home) == ["Changed elsewhere"]


def test_delete_undo_and_trash(signed_in, user):
    page, home = signed_in, user.list("Home")
    user.todo(home, "Old")
    page.reload()
    page.get_by_role("link", name="Home", exact=True).click()
    button(page, "Delete Old").click()
    expect(page.get_by_role("status")).to_be_visible()
    button(page, "Undo").click()
    button(page, "Delete Old").click()
    expect(page.get_by_role("link", name="Old", exact=True)).to_have_count(0)
    page.get_by_role("link", name="Trash", exact=True).click()
    button(page, "Restore Old").click()
    expect(page.get_by_role("status")).to_be_visible()
    assert user.titles(home) == ["Old"]


def test_creating_an_api_token(signed_in, base_url):
    page = signed_in
    page.get_by_role("link", name="Settings", exact=True).click()
    page.get_by_label("Token name").fill("Script")
    button(page, "Create token").click()
    token = page.get_by_role("status").get_by_role("textbox").input_value()
    headers = {"Authorization": f"Bearer {token}"}
    assert httpx.get(f"{base_url}/api/v1/me", headers=headers).status_code == 200
    page.goto(page.url)
    expect(page.get_by_label("Token name")).to_be_visible()
    assert token not in page.content()


def test_creating_an_app_password(signed_in, base_url, user):
    page = signed_in
    page.goto(f"{base_url}/settings")
    page.get_by_label("App name").fill("Phone")
    button(page, "Create app password").click()
    password = page.get_by_role("status").get_by_role("textbox").input_value()
    root = httpx.request("PROPFIND", f"{base_url}/dav/", auth=(user.user["email"], password), headers={"Depth": "0"})
    assert root.status_code == 207
    page.goto(f"{base_url}/settings")
    assert password not in page.content()


def test_recommendations(signed_in, user):
    user.todo(user.list("Home"), "Pay rent", priority="high")
    signed_in.reload()
    expect(signed_in.get_by_role("heading", name="Today", exact=True)).to_be_visible()
    signed_in.get_by_role("link", name="Pay rent", exact=True).click()
    expect(signed_in.get_by_label("Title")).to_have_value("Pay rent")


def test_repeating_todo(signed_in, user):
    page = signed_in
    todo = user.todo(user.list("Home"), "Water plants", due={"date": "2050-01-01"})
    page.reload()
    page.get_by_role("link", name="Home", exact=True).click()
    page.get_by_role("link", name="Water plants", exact=True).click()
    page.get_by_label("Repeats").select_option(label="Every week")
    button(page, "Save").click()
    expect(page.get_by_text("Every week")).to_be_visible()
    todo = user.get(f"/todos/{todo['id']}").json()
    assert (todo["recurrence"], todo["due"]) == ("FREQ=WEEKLY", {"date": "2050-01-01"})
    user.patch(todo, {"recurrence": "FREQ=MONTHLY;BYDAY=-1FR"})
    page.get_by_role("link", name="Water plants", exact=True).click()
    button(page, "Save").click()  # leaves a rule the form can't express alone
    expect(page.get_by_text("Custom")).to_be_visible()
    assert user.get(f"/todos/{todo['id']}").json()["recurrence"] == "FREQ=MONTHLY;BYDAY=-1FR"


def test_forms_are_protected_from_other_sites(base_url, user):
    with httpx.Client(base_url=base_url, follow_redirects=False) as browser:
        credentials = {"email": user.user["email"], "password": PASSWORD}
        response = browser.post("/sign-in", data=credentials, headers={"Origin": "https://evil.example"})
        assert response.status_code >= 400
        assert browser.get("/").status_code in (302, 303)


def test_session_cookie(signed_in):
    cookies = signed_in.context.cookies()
    assert cookies
    for cookie in cookies:
        assert cookie["httpOnly"] and cookie["sameSite"] in ("Lax", "Strict"), cookie["name"]


def test_signing_out_ends_the_session_on_the_server(signed_in, base_url):
    stolen = {cookie["name"]: cookie["value"] for cookie in signed_in.context.cookies()}
    assert httpx.get(base_url, cookies=stolen).status_code == 200
    button(signed_in, "Sign out").click()
    expect(button(signed_in, "Sign in")).to_be_visible()
    assert httpx.get(base_url, cookies=stolen).status_code in (302, 303)


def test_accepting_an_invitation(page, user, base_url, mail_to):
    home, guest = user.list("Shared"), unique_email()
    user.post(f"/lists/{home['id']}/invitations", {"email": guest, "role": "viewer"})
    user.todo(home, "Look only")
    page.goto(re.search(r"https?://\S+", mail_to(guest)["text"])[0])
    page.goto("/sign-up")
    page.get_by_label("Name").fill("Guest")
    page.get_by_label("Email").fill(guest)
    page.get_by_label("Password").fill(PASSWORD)
    button(page, "Create account").click()
    button(page, "Accept invitation").click()

    expect(page.get_by_role("heading", name="Shared")).to_be_visible()
    expect(page.get_by_role("link", name="Look only")).to_be_visible()
    for name in ("Add to-do", "Complete Look only", "Delete Look only"):
        expect(button(page, name)).to_have_count(0)
    page.get_by_role("link", name="Look only").click()
    expect(page.get_by_role("heading", name="Look only")).to_be_visible()


def test_inviting_and_activity(signed_in, user, mail_to):
    page, _home, guest = signed_in, user.list("Home"), unique_email()
    page.reload()
    page.get_by_role("link", name="Home", exact=True).click()
    page.get_by_role("link", name="Members", exact=True).click()
    page.get_by_label("Email").fill(guest)
    page.get_by_label("Role", exact=True).select_option("Editor")
    button(page, "Send invitation").click()
    expect(page.get_by_role("status")).to_contain_text(guest)
    mail_to(guest)
    page.goto(page.url.replace("/members", "/activity"))
    expect(page.get_by_role("listitem").filter(has_text=user.user["name"])).to_have_count(2)


@pytest.mark.parametrize("page", [True], indirect=True, ids=["js"])
def test_live_updates_in_the_page(signed_in, user):
    page, home = signed_in, user.list("Home")
    page.reload()
    page.get_by_role("link", name="Home", exact=True).click()
    page.get_by_label("New to-do").fill("Half typed")
    todo = user.todo(home, "From elsewhere")
    expect(page.get_by_role("link", name="From elsewhere", exact=True)).to_be_visible(timeout=3000)
    user.patch(todo, {"title": "Renamed"})
    expect(page.get_by_role("link", name="Renamed", exact=True)).to_be_visible(timeout=3000)
    expect(page.get_by_label("New to-do")).to_have_value("Half typed")
