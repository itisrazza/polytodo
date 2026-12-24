import os
import re
import time

import httpx
import pytest

from client import Api, sign_up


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
