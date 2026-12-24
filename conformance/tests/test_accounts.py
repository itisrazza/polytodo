import httpx
import pytest

from client import PASSWORD, Api, codes, sign_in, sign_up, unique_email

VALID = {"name": "Sam", "password": PASSWORD}


def test_health(base_url):
    assert httpx.get(f"{base_url}/health/live").status_code == 200
    assert httpx.get(f"{base_url}/health/ready").status_code == 200


def test_sign_up_and_profile(api):
    me = api.get("/me").json()
    assert me == api.user
    assert me["time_zone"] == "UTC"

    changed = api.request("PATCH", "/me", {"name": "Alex", "time_zone": "Pacific/Auckland"}, status=200).json()
    assert (changed["name"], changed["time_zone"]) == ("Alex", "Pacific/Auckland")
    assert api.get("/me").json() == changed


@pytest.mark.parametrize(
    ("fields", "expected"),
    [
        ({"email": None}, {"email": "required"}),
        ({"email": "nonsense"}, {"email": "invalid"}),
        ({"name": "  "}, {"name": "required"}),
        ({"name": "x" * 201}, {"name": "too_long"}),
        ({"password": "short"}, {"password": "too_short"}),
        ({"password": "é" * 37}, {"password": "too_long"}),
        ({"time_zone": "Mars/Olympus"}, {"time_zone": "invalid"}),
        ({"admin": True}, {"admin": "unknown_field"}),
    ],
)
def test_sign_up_validation(anonymous, fields, expected):
    body = {"email": unique_email(), **VALID, **fields}
    assert codes(anonymous.post("/users", body, status=422)) == expected


def test_missing_fields_are_all_reported(anonymous):
    expected = {"email": "required", "name": "required", "password": "required"}
    assert codes(anonymous.post("/users", {}, status=422)) == expected


def test_email_is_unique_ignoring_case(anonymous, base_url):
    email = unique_email()
    sign_up(base_url, email=email)
    assert codes(anonymous.post("/users", {"email": email.upper(), **VALID}, status=422)) == {"email": "taken"}
    sign_in(base_url, email.upper())


def test_wrong_password_and_unknown_account_look_the_same(anonymous, api):
    wrong = anonymous.post("/sessions", {"email": api.user["email"], "password": "wrong password"}, status=401)
    unknown = anonymous.post("/sessions", {"email": unique_email(), "password": "wrong password"}, status=401)
    assert wrong.json() == unknown.json()


def test_sign_in_attempts_are_limited(anonymous, base_url, api):
    credentials = {"email": api.user["email"], "password": PASSWORD}
    wrong = {**credentials, "password": "wrong password"}
    for _ in range(9):
        anonymous.post("/sessions", wrong, status=401)
    anonymous.post("/sessions", credentials)  # signing in resets the count
    for _ in range(10):
        anonymous.post("/sessions", wrong, status=401)

    blocked = anonymous.post("/sessions", credentials, status=429)
    assert 0 < int(blocked.headers["Retry-After"]) <= 15 * 60
    sign_up(base_url)  # other accounts are unaffected


@pytest.mark.clock
def test_sign_in_limit_expires(anonymous, api, set_clock):
    credentials = {"email": api.user["email"], "password": PASSWORD}
    set_clock("2030-01-01T12:00:00Z")
    for _ in range(10):
        anonymous.post("/sessions", {**credentials, "password": "wrong password"}, status=401)
    set_clock("2030-01-01T12:14:00Z")
    anonymous.post("/sessions", credentials, status=429)
    set_clock("2030-01-01T12:15:01Z")
    anonymous.post("/sessions", credentials)


def test_requests_need_a_valid_token(anonymous, base_url):
    assert "Bearer" in anonymous.get("/me", status=401).headers["WWW-Authenticate"]
    Api(base_url, "nonsense").get("/lists", status=401)


def test_signing_out_revokes_only_that_token(api, base_url):
    other = sign_in(base_url, api.user["email"])
    api.request("DELETE", "/sessions/current", status=204)
    api.get("/me", status=401)
    other.get("/me")


def test_read_only_token(api, base_url, home):
    reader = sign_in(base_url, api.user["email"], access="read", name="Reader")
    assert reader.get("/lists").json()["items"] == [home]
    reader.post("/lists", {"name": "No"}, status=403)
    reader.patch(home, {"name": "No"}, status=403)
    reader.delete(home, status=403)
    reader.request("DELETE", "/sessions/current", status=204)


@pytest.mark.parametrize("body", ["", "{", "[]", '"text"', "null", b'{"name": "\xff"}'])
def test_malformed_bodies(api, body):
    api.request("POST", "/lists", status=400, content=body, headers={"Content-Type": "application/json"})
