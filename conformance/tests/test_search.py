"""Search. Results may lag behind changes, so tests wait for what they expect."""

import pytest

from client import codes
from conftest import eventually


def found(api, query):
    return sorted(todo["title"] for todo in api.pages("/search", q=query))


@pytest.fixture
def words(api, home):
    api.todo(home, "Buy oat milk", description="From the corner shop, not the either/or place")
    api.todo(home, "Milkshake recipe")
    api.todo(home, "Écrire à Zoë", description="ПРИВЕТ, call 555-0199 or mail zoe@example.com")
    eventually(lambda: found(api, "zoë"))


@pytest.mark.parametrize(
    ("query", "titles"),
    [
        ("milk", ["Buy oat milk"]),
        ("MILK oat", ["Buy oat milk"]),
        ("shop buy", ["Buy oat milk"]),  # across title and description
        ("milk recipe", []),
        ("or", ["Buy oat milk", "Écrire à Zoë"]),  # common words count too
        ("corner shop, not", ["Buy oat milk"]),
        ("ZOË привет", ["Écrire à Zoë"]),
        ("555-0199", ["Écrire à Zoë"]),
        ("either/or", ["Buy oat milk"]),
        ("0199", ["Écrire à Zoë"]),
        ("example.com", ["Écrire à Zoë"]),
        ("' OR 1=1 --", []),
        ("milk & !oat | (", ["Buy oat milk"]),
        ("%", []),
        ("...", []),
    ],
)
def test_matching(api, words, query, titles):
    assert found(api, query) == titles


def test_only_what_the_user_can_read(api, home, join, base_url):
    hidden = api.list("Hidden")
    member = join(home, "viewer")
    api.todo(home, "Shared secret")
    api.todo(hidden, "Private secret")
    eventually(lambda: len(found(api, "secret")) == 2)
    assert found(member, "secret") == ["Shared secret"]


def test_follows_changes(api, home):
    todo = api.todo(home, "Alpha")
    gone = api.todo(home, "Beta alpha")
    eventually(lambda: len(found(api, "alpha")) == 2)
    api.delete(gone)
    assert found(api, "alpha") == ["Alpha"]  # deletion is immediate
    api.patch(todo, {"title": "Gamma"})
    eventually(lambda: found(api, "alpha") == [])
    assert found(api, "gamma") == ["Gamma"]
    api.restore(gone)
    eventually(lambda: found(api, "alpha") == ["Beta alpha"])


def test_pages(api, home):
    for n in range(5):
        api.todo(home, f"Item {n}")
    eventually(lambda: len(found(api, "item")) == 5)
    assert len({todo["id"] for todo in api.pages("/search", q="item", limit=2)}) == 5


def test_invalid(api):
    for params in ({}, {"q": ""}, {"q": "x" * 501}):
        assert codes(api.get("/search", params=params, status=422)) == {"q": "invalid"}
