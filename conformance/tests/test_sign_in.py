"""Other ways to sign in: passkeys, and an OpenID Connect provider."""

import json
import re
import uuid

import httpx
import pytest
from playwright.sync_api import expect

from client import PASSWORD, sign_up, unique_email
from conftest import button, sign_in


def claims_for(email, **claims):
    return {"sub": uuid.uuid4().hex, "email": email, "email_verified": True, "name": "Robin", **claims}


def approve(page, claims):
    page.get_by_label("Claims").fill(json.dumps(claims))
    button(page, "Approve").click()


def hidden_fields(response):
    inputs = [dict(re.findall(r'(\w+)="([^"]*)"', tag)) for tag in re.findall(r"<input [^>]*>", response.text)]
    return {field["name"]: field["value"] for field in inputs if field["type"] == "hidden"}


# The rest of the flow doesn't need a browser.
class Visitor(httpx.Client):
    def __init__(self, base_url):
        super().__init__(base_url=base_url, follow_redirects=True, timeout=20)

    def continue_with_example(self, claims):
        form = self.get(self.link("Continue with Example", self.get("/sign-in")))
        return self.post(str(form.url), data=hidden_fields(form) | {"claims": json.dumps(claims)})

    def sign_in(self, email):
        fields = hidden_fields(self.get("/sign-in")) | {"email": email, "password": PASSWORD}
        return self.post("/sign-in", data=fields, headers={"Origin": str(self.base_url).rstrip("/")})

    @staticmethod
    def link(name, response):
        return re.search(rf'<a [^>]*href="([^"]+)"[^>]*>{name}</a>', response.text)[1]

    def is_signed_in(self):
        response = self.get("/settings")
        return response.status_code == 200 and response.url.path == "/settings"


@pytest.fixture
def visitor(base_url):
    with Visitor(base_url) as client:
        yield client


@pytest.mark.browser
def test_new_account_from_a_provider(page):
    claims = claims_for(unique_email(), zoneinfo="Asia/Tokyo")
    for _ in range(2):  # signs up, then signs in to the same account
        page.goto("/sign-in")
        page.get_by_role("link", name="Continue with Example").click()
        approve(page, claims)
        page.get_by_role("link", name="Settings", exact=True).click()
        expect(page.get_by_label("Name", exact=True)).to_have_value("Robin")
        expect(page.get_by_label("Time zone")).to_have_value("Asia/Tokyo")
        claims["email"] = unique_email()  # accounts are recognised by sub, not by address
        button(page, "Sign out").click()


@pytest.mark.browser
def test_linking_from_sign_in(page, user, visitor):
    claims = claims_for(user.user["email"].upper())
    page.goto("/sign-in")
    page.get_by_role("link", name="Continue with Example").click()
    approve(page, claims)
    expect(button(page, "Sign in")).to_be_visible()
    page.goto("/")
    expect(button(page, "Sign in")).to_be_visible()  # not signed in yet

    page.get_by_role("link", name="Continue with Example").click()
    approve(page, claims)
    sign_in(page, user.user["email"])
    visitor.continue_with_example(claims)
    assert not visitor.is_signed_in()  # nor linked until confirmed
    button(page, "Link account").click()
    expect(page.get_by_role("status")).to_be_visible()
    visitor.continue_with_example(claims)
    assert visitor.is_signed_in()


@pytest.mark.browser
def test_linking_from_settings(signed_in, visitor):
    page = signed_in
    claims = claims_for(unique_email())  # a different address is fine: they are signed in
    page.get_by_role("link", name="Settings", exact=True).click()
    page.get_by_role("link", name="Link Example").click()
    approve(page, claims)
    button(page, "Link account").click()
    visitor.continue_with_example(claims)
    assert visitor.is_signed_in()


def test_unverified_address_of_an_existing_account(visitor, base_url):
    email = sign_up(base_url).user["email"]
    for unverified in (False, None, "true"):
        visitor.continue_with_example(claims_for(email, email_verified=unverified))
        # Signing in would go on to the page for linking, if there were anything to link.
        assert "Link account" not in visitor.sign_in(email).text
        assert visitor.is_signed_in()
        visitor.cookies.clear()


@pytest.mark.parametrize(
    "claims",
    [
        {"iss": "http://localhost:8025/other"},
        {"aud": "someone-else"},
        {"aud": ["polytodo", "someone-else"], "azp": "someone-else"},
        {"nonce": "another"},
        {"nonce": None},
        {"exp": 1_700_000_000},
        {"exp": None},
        {"sub": None},
        {"signed": "not at all"},
        {"signed": "with the client secret"},
        {"signed": "with another key"},
    ],
    ids=str,
)
def test_bad_tokens(visitor, claims):
    response = visitor.continue_with_example(claims_for(unique_email()) | claims)
    assert 'role="alert"' in response.text
    assert not visitor.is_signed_in()


def test_a_callback_needs_the_browser_that_started(visitor, base_url):
    with Visitor(base_url) as attacker:
        attacker.follow_redirects = False
        form = httpx.get(attacker.get(attacker.link("Continue with Example", attacker.get("/sign-in"))).headers["Location"])
        claims = json.dumps(claims_for(unique_email()))
        callback = attacker.post(str(form.url), data=hidden_fields(form) | {"claims": claims}).headers["Location"]
        visitor.get(callback)
        assert not visitor.is_signed_in()
        # Nor does having one's own attempt under way help.
        visitor.follow_redirects = False
        visitor.get("/sign-in/oidc")
        visitor.follow_redirects = True
        visitor.get(callback)
        assert not visitor.is_signed_in()
        assert attacker.get(callback).status_code in (302, 303)
        assert attacker.is_signed_in()
        attacker.cookies.clear()
        attacker.get(callback)
        assert not attacker.is_signed_in()


def test_declining(visitor):
    form = visitor.get(visitor.link("Continue with Example", visitor.get("/sign-in")))
    assert 'role="alert"' in visitor.post(str(form.url), data=hidden_fields(form) | {"deny": "1"}).text
    assert not visitor.is_signed_in()


@pytest.fixture
def authenticator(request, page):
    """Adds a device that holds passkeys to the page. verified says if its owner is recognised."""
    if "no-js" in request.node.name:
        pytest.skip("passkeys need JavaScript")
    session = page.context.new_cdp_session(page)
    session.send("WebAuthn.enable")
    options = {"protocol": "ctap2", "transport": "internal", "hasResidentKey": True, "hasUserVerification": True}
    options |= {"isUserVerified": True, "automaticPresenceSimulation": True}
    device = session.send("WebAuthn.addVirtualAuthenticator", {"options": options})["authenticatorId"]
    return lambda command, **params: session.send(f"WebAuthn.{command}", {"authenticatorId": device, **params})


@pytest.mark.browser
def test_passkeys(authenticator, signed_in):
    page = signed_in
    page.get_by_role("link", name="Settings", exact=True).click()
    page.get_by_label("Passkey name").fill("Laptop")
    button(page, "Add passkey").click()
    expect(button(page, "Remove Laptop")).to_be_visible()
    button(page, "Sign out").click()

    button(page, "Sign in with a passkey").click()
    expect(page.get_by_role("heading", name="Lists")).to_be_visible()

    page.get_by_role("link", name="Settings", exact=True).click()
    button(page, "Remove Laptop").click()
    expect(button(page, "Remove Laptop")).to_have_count(0)
    button(page, "Sign out").click()
    button(page, "Sign in with a passkey").click()
    expect(page.get_by_role("alert")).to_be_visible()
    page.goto("/")
    expect(button(page, "Sign in")).to_be_visible()


@pytest.mark.browser
def test_passkey_answers_cannot_be_reused(authenticator, signed_in):
    page = signed_in
    page.get_by_role("link", name="Settings", exact=True).click()
    page.get_by_label("Passkey name").fill("Laptop")
    button(page, "Add passkey").click()
    expect(button(page, "Remove Laptop")).to_be_visible()
    button(page, "Sign out").click()
    with page.expect_request(lambda request: "credential" in (request.post_data or "")) as sent:
        button(page, "Sign in with a passkey").click()
    expect(page.get_by_role("heading", name="Lists")).to_be_visible()
    button(page, "Sign out").click()
    expect(button(page, "Sign in")).to_be_visible()

    script = """async ([url, body]) => {
      const token = document.querySelector("meta[name=csrf-token]")?.content
      const headers = { "Content-Type": "application/json", "X-CSRF-Token": token }
      return (await fetch(url, { method: "POST", headers, body })).status
    }"""
    assert page.evaluate(script, [sent.value.url, sent.value.post_data]) >= 400
    page.goto("/")
    expect(button(page, "Sign in")).to_be_visible()


@pytest.mark.parametrize(
    "credential",
    [
        {},
        {"id": "YQ", "rawId": "YQ", "type": "public-key", "response": None},
        {"id": "YQ", "rawId": "YQ", "type": "public-key", "response": {"clientDataJSON": "e30"}},
        {"id": "!", "rawId": "!", "type": "x", "response": {"clientDataJSON": "***", "authenticatorData": "AA", "signature": "AA"}},
    ],
    ids=["empty", "null", "incomplete", "not base64"],
)
@pytest.mark.browser
def test_nonsense_from_a_device(page, credential, request):
    """Pretends to be a broken authenticator, since the endpoints aren't part of the spec."""
    if "no-js" in request.node.name:
        pytest.skip("passkeys need JavaScript")
    page.add_init_script(f"navigator.credentials.get = async () => ({{ toJSON: () => ({json.dumps(credential)}) }})")
    page.goto("/sign-in")
    with page.expect_response(lambda response: "credential" in (response.request.post_data or "")) as response:
        button(page, "Sign in with a passkey").click()
    assert 400 <= response.value.status < 500
    expect(page.get_by_role("alert")).to_be_visible()
