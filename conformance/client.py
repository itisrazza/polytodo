"""An API client that checks every response against spec/openapi.yaml."""

import json
import re
import uuid
from pathlib import Path

import httpx
import yaml
from jsonschema import Draft202012Validator

SPEC = yaml.safe_load((Path(__file__).parent.parent / "spec" / "openapi.yaml").read_text())
PATHS = [
    (re.compile(re.sub(r"\{\w+\}", "[^/]+", path)), operations)
    for path, operations in sorted(SPEC["paths"].items(), key=lambda item: "{" in item[0])
]
PASSWORD = "correct horse battery"


def _resolve(node):
    while "$ref" in node:
        target = SPEC
        for part in node["$ref"].removeprefix("#/").split("/"):
            target = target[part]
        node = target
    return node


def check_response(response: httpx.Response):
    path = response.request.url.path.removeprefix("/api/v1")
    operations = next((ops for pattern, ops in PATHS if pattern.fullmatch(path)), None)
    assert operations, f"{path} is not in openapi.yaml"
    where = f"{response.request.method} {path} -> {response.status_code}"
    documented = operations[response.request.method.lower()]["responses"]
    assert str(response.status_code) in documented, f"undocumented: {where}\n{response.text[:500]}"

    expected = _resolve(documented[str(response.status_code)])
    for header in expected.get("headers", {}):
        assert header in response.headers, f"{where} has no {header}"
    if "content" not in expected:
        assert not response.content, f"{where} should have no body"
        return
    ((media_type, content),) = expected["content"].items()
    if media_type == "*/*":
        return
    assert response.headers["content-type"].split(";")[0] == media_type, where
    schema = {**content["schema"], "components": SPEC["components"]}
    errors = [f"{e.json_path}: {e.message}" for e in Draft202012Validator(schema).iter_errors(response.json())]
    assert not errors, f"{where}: {errors}"


class Api:
    def __init__(self, base_url: str, token: str | None = None):
        headers = {"Authorization": f"Bearer {token}"} if token else {}
        self.base_url = base_url
        self.token = token
        self.http = httpx.Client(base_url=f"{base_url}/api/v1", headers=headers, timeout=20)

    def request(self, method, path, body=None, *, status, **options) -> httpx.Response:
        if body is not None:
            media_type = "application/merge-patch+json" if method == "PATCH" else "application/json"
            options["content"] = json.dumps(body)
            options["headers"] = {"Content-Type": media_type, **options.get("headers", {})}
        response = self.http.request(method, path, **options)
        assert response.status_code == status, f"{method} {path}: {response.status_code} {response.text[:500]}"
        check_response(response)
        return response

    def get(self, path, *, status=200, **options):
        return self.request("GET", path, status=status, **options)

    def post(self, path, body=None, *, status=201, **options):
        return self.request("POST", path, body, status=status, **options)

    def patch(self, item, changes, *, status=200, version=None):
        headers = {"If-Match": version or etag(item)}
        return self.request("PATCH", path_of(item), changes, status=status, headers=headers)

    def delete(self, item, *, status=204, version=None):
        return self.request("DELETE", path_of(item), status=status, headers={"If-Match": version or etag(item)})

    def restore(self, item, *, status=200):
        return self.post(f"{path_of(item)}/restore", status=status)

    def attach(self, todo, name="notes.txt", data=b"hello", media_type="text/plain", *, status=201):
        files = {"file": (name, data, media_type)}
        return self.request("POST", f"{path_of(todo)}/attachments", status=status, files=files)

    # Shortcuts returning the parsed item.

    def list(self, name="Home", **fields):
        return self.post("/lists", {"name": name, **fields}).json()

    def todo(self, parent, title="Buy milk", **fields):
        return self.post(f"/lists/{parent['id']}/todos", {"title": title, **fields}).json()

    def titles(self, parent, **params):
        return [todo["title"] for todo in self.pages(f"/lists/{parent['id']}/todos", **params)]

    def pages(self, path, **params):
        """Every item, following cursors."""
        items = []
        while True:
            page = self.get(path, params=params).json()
            items += page["items"]
            if page["next_cursor"] is None:
                return items
            assert page["items"], "an empty page has a next_cursor"
            params["cursor"] = page["next_cursor"]


def path_of(item):
    return f"/todos/{item['id']}" if "list_id" in item else f"/lists/{item['id']}"


def etag(item):
    """The version in quotes, so items from a page can be changed without fetching them again."""
    return f'"{item["version"]}"'


def unique_email():
    return f"{uuid.uuid4().hex}@example.com"


def sign_up(base_url, **fields) -> Api:
    fields = {"email": unique_email(), "name": "Sam", "password": PASSWORD, **fields}
    anonymous = Api(base_url)
    user = anonymous.post("/users", fields).json()
    api = sign_in(base_url, fields["email"], fields["password"])
    api.user = user
    return api


def sign_in(base_url, email, password=PASSWORD, **fields) -> Api:
    session = Api(base_url).post("/sessions", {"email": email, "password": password, **fields}).json()
    return Api(base_url, session["token"])


def codes(response):
    """{field: code} from a validation problem."""
    return {error["field"]: error["code"] for error in response.json()["errors"]}
