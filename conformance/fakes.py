"""Stand-ins for the services an app talks to. `run` starts this beside the tests.

SMTP on port 1025. HTTP on port 8025:
  GET /mail?to=ADDRESS   messages received for an address, oldest first
  /oidc                  an OpenID Connect provider that lets people be whoever they say
"""

import base64
import email
import email.policy
import hashlib
import html
import json
import secrets
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlencode, urlsplit

import jwt
from aiosmtpd.controller import Controller
from cryptography.hazmat.primitives.asymmetric import rsa

ISSUER = "http://localhost:8025/oidc"
CLIENT = "Basic " + base64.b64encode(b"polytodo:oidc-secret").decode()

messages = []
codes = {}
key, other_key = (rsa.generate_private_key(public_exponent=65537, key_size=2048) for _ in range(2))
key_id = secrets.token_hex(8)


class Mail:
    async def handle_DATA(self, server, session, envelope):
        message = email.message_from_bytes(envelope.content, policy=email.policy.default)
        text = message.get_body(("plain", "html")).get_content()
        messages.append({"to": envelope.rcpt_tos, "subject": message["subject"], "text": text})
        return "250 OK"


class Http(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlsplit(self.path)
        query = {name: values[0] for name, values in parse_qs(url.query).items()}
        if url.path == "/mail":
            return self.json([m for m in list(messages) if query["to"] in m["to"]])
        if url.path == "/oidc/.well-known/openid-configuration":
            names = {"authorization_endpoint": "authorize", "token_endpoint": "token", "jwks_uri": "jwks"}
            return self.json({"issuer": ISSUER} | {name: f"{ISSUER}/{path}" for name, path in names.items()})
        if url.path == "/oidc/jwks":
            public = json.loads(jwt.algorithms.RSAAlgorithm.to_jwk(key.public_key()))
            return self.json({"keys": [public | {"kid": key_id, "use": "sig", "alg": "RS256"}]})
        if url.path == "/oidc/authorize":
            fields = "".join(f'<input type="hidden" name="{html.escape(k)}" value="{html.escape(v)}">' for k, v in query.items())
            return self.respond(200, "text/html", f"""<!DOCTYPE html><title>Example</title><form method="post">{fields}
                <label>Claims <textarea name="claims">{{}}</textarea></label>
                <button>Approve</button><button name="deny" value="1">Deny</button></form>""".encode())
        self.send_error(404)

    def do_POST(self):
        body = self.rfile.read(int(self.headers["Content-Length"])).decode()
        form = {name: values[0] for name, values in parse_qs(body).items()}
        if self.path.startswith("/oidc/authorize"):
            if form.get("deny"):
                result = {"error": "access_denied"}
            else:
                assert form["response_type"] == "code" and form["code_challenge_method"] == "S256" and form["client_id"] == "polytodo"
                assert "openid" in form["scope"].split()
                result = {"code": secrets.token_urlsafe()}
                codes[result["code"]] = form
            self.send_response(303)
            self.send_header("Location", f"{form['redirect_uri']}?{urlencode(result | {'state': form['state']})}")
            self.send_header("Content-Length", "0")
            return self.end_headers()
        if self.path == "/oidc/token":
            return self.token(form)
        self.send_error(404)

    def token(self, form):
        asked = codes.pop(form.get("code"), None)
        challenge = base64.urlsafe_b64encode(hashlib.sha256(form.get("code_verifier", "").encode()).digest()).rstrip(b"=")
        if self.headers["Authorization"] != CLIENT:
            return self.json({"error": "invalid_client"}, 401)
        if not asked or form["redirect_uri"] != asked["redirect_uri"] or challenge.decode() != asked["code_challenge"]:
            return self.json({"error": "invalid_grant"}, 400)

        now = int(time.time())
        claims = {"iss": ISSUER, "aud": "polytodo", "iat": now, "exp": now + 300, "nonce": asked["nonce"]}
        claims |= json.loads(asked["claims"])
        signed = claims.pop("signed", "properly")
        claims = {name: value for name, value in claims.items() if value is not None}
        headers = {"kid": key_id}
        if signed == "not at all":
            token = jwt.encode(claims, None, algorithm="none", headers=headers)
        elif signed == "with the client secret":
            token = jwt.encode(claims, "oidc-secret", algorithm="HS256", headers=headers)
        else:
            token = jwt.encode(claims, key if signed == "properly" else other_key, algorithm="RS256", headers=headers)
        self.json({"access_token": secrets.token_urlsafe(), "token_type": "Bearer", "id_token": token})

    def json(self, body, status=200):
        self.respond(status, "application/json", json.dumps(body).encode())

    def respond(self, status, media_type, data):
        self.send_response(status)
        self.send_header("Content-Type", media_type)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *_):
        pass


if __name__ == "__main__":
    Controller(Mail(), hostname="127.0.0.1", port=1025).start()
    ThreadingHTTPServer(("127.0.0.1", 8025), Http).serve_forever()
