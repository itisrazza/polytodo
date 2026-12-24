import os
import re
import time

import httpx
import pytest
from playwright.sync_api import expect, sync_playwright

from client import PASSWORD, Api, sign_up


@pytest.fixture(scope="session")
def base_url():
    return os.environ["POLYTODO_URL"].rstrip("/")


@pytest.fixture
def anonymous(base_url):
    return Api(base_url)


@pytest.fixture
def api(base_url):
    """A client signed in as a new user."""
    return sign_up(base_url)


@pytest.fixture
def home(api):
    return api.list("Home")


def eventually(check, seconds=6):
    """Polls until check returns something true, for effects that may lag."""
    deadline = time.monotonic() + seconds
    while True:
        result = check()
        if result or time.monotonic() > deadline:
            assert result
            return result
        time.sleep(0.1)


@pytest.fixture
def mail_to():
    """Waits for the nth email to an address."""

    def wait(address, count=1):
        def received():
            messages = httpx.get("http://127.0.0.1:8025/mail", params={"to": address}).json()
            return len(messages) >= count and messages

        return eventually(received, seconds=10)[count - 1]

    return wait


@pytest.fixture
def join(api, base_url, mail_to):
    """Adds a new user to one of api's lists."""

    def add(item, role="editor", **fields):
        user = sign_up(base_url, **fields)
        api.post(f"/lists/{item['id']}/invitations", {"email": user.user["email"], "role": role})
        token = invitation_token(mail_to(user.user["email"]))
        user.post(f"/invitations/{token}/accept", status=200)
        return user

    return add


def invitation_token(message):
    return re.search(r"/invitations/(\S+)", message["text"])[1]


@pytest.fixture
def set_clock(base_url):
    def set_to(now):
        httpx.post(f"{base_url}/__test__/clock", json={"now": now}).raise_for_status()

    yield set_to
    set_to(None)


# For the HTML UI. Names come from spec/ui.md.


@pytest.fixture(scope="session")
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
