import os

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


@pytest.fixture
def set_clock(base_url):
    def set_to(now):
        httpx.post(f"{base_url}/__test__/clock", json={"now": now}).raise_for_status()

    yield set_to
    set_to(None)
