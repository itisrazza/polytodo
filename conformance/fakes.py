"""Stand-ins for the services an app talks to. `run` starts this beside the tests.

SMTP on port 1025. HTTP on port 8025:
  GET /mail?to=ADDRESS   messages received for an address, oldest first
  /ai                    an AI provider with Anthropic's Messages API, which does as the prompt says:
                         see `reply`. GET /ai/requests?containing=TEXT returns what it was sent
  /otlp                  an OpenTelemetry collector. GET /otlp/spans?trace=ID returns a trace's spans, and
                         GET /otlp/metrics the names of the metrics received
  /oidc                  an OpenID Connect provider that lets people be whoever they say
"""

import base64
import email
import email.policy
import gzip
import hashlib
import html
import json
import re
import secrets
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlencode, urlsplit

import jwt
from aiosmtpd.controller import Controller
from cryptography.hazmat.primitives.asymmetric import rsa
from opentelemetry.proto.collector.metrics.v1.metrics_service_pb2 import ExportMetricsServiceRequest
from opentelemetry.proto.collector.trace.v1.trace_service_pb2 import ExportTraceServiceRequest

ISSUER = "http://localhost:8025/oidc"
CLIENT = "Basic " + base64.b64encode(b"polytodo:oidc-secret").decode()

messages = []
prompts = []
spans = []
metrics = set()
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
        if url.path == "/ai/requests":
            return self.json([p for p in list(prompts) if query["containing"] in json.dumps(p)])
        if url.path == "/otlp/spans":
            return self.json([span for span in list(spans) if span["trace"] == query["trace"]])
        if url.path == "/otlp/metrics":
            return self.json(sorted(metrics))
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
        body = self.rfile.read(int(self.headers["Content-Length"]))
        if self.path.startswith("/otlp/"):
            return self.collect(body)
        body = body.decode()
        if self.path == "/ai/v1/messages":
            return self.reply(json.loads(body))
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

    def collect(self, body):
        if self.headers["Content-Encoding"] == "gzip":
            body = gzip.decompress(body)
        if self.path == "/otlp/v1/traces":
            for resource in ExportTraceServiceRequest.FromString(body).resource_spans:
                for scope in resource.scope_spans:
                    for span in scope.spans:
                        ids = {"trace": span.trace_id.hex(), "id": span.span_id.hex(), "parent": span.parent_span_id.hex()}
                        spans.append({**ids, "name": span.name, "kind": span.kind, "all": str(span)})
        else:
            for resource in ExportMetricsServiceRequest.FromString(body).resource_metrics:
                metrics.update(metric.name for scope in resource.scope_metrics for metric in scope.metrics)
        self.respond(200, "application/x-protobuf", b"")

    def reply(self, prompt):
        """Finds "fake:" in the prompt, followed by JSON in base64url with any of:
        text      the reply, whole or in pieces, where {long} becomes 5,000 letters
        pause     seconds before each piece
        stop      the reason for stopping
        status    an HTTP status to fail with
        garbage   true to send something that isn't a reply at all
        """
        if "fake-key" not in (self.headers["x-api-key"], (self.headers["Authorization"] or "").removeprefix("Bearer ")):
            return self.json({"type": "error", "error": {"type": "authentication_error", "message": "Wrong key"}}, 401)
        prompts.append(prompt)
        found = re.search(r"fake:([\w-]+)", json.dumps(prompt["messages"]))
        plan = json.loads(base64.urlsafe_b64decode(found[1] + "==")) if found else {"status": 500}
        if "status" in plan:
            return self.json({"type": "error", "error": {"type": "api_error", "message": "As asked"}}, plan["status"])
        if plan.get("garbage"):
            return self.respond(200, "text/event-stream", b"event: message_start\ndata: {]\n\n")

        text = plan.get("text", "")
        pieces = [piece.replace("{long}", "a" * 5000) for piece in ([text] if isinstance(text, str) else text)]
        pause = plan.get("pause", 0)
        stop, usage = plan.get("stop", "end_turn"), {"input_tokens": 100, "output_tokens": 20}
        message = {"id": f"msg_{secrets.token_hex(8)}", "type": "message", "role": "assistant", "model": prompt["model"]}
        if not prompt.get("stream"):
            time.sleep(pause * len(pieces))
            content = [{"type": "text", "text": "".join(pieces)}]
            return self.json({**message, "content": content, "stop_reason": stop, "stop_sequence": None, "usage": usage})

        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        try:
            started = {**message, "content": [], "stop_reason": None, "stop_sequence": None, "usage": {**usage, "output_tokens": 0}}
            self.event("message_start", message=started)
            self.event("content_block_start", index=0, content_block={"type": "text", "text": ""})
            for piece in pieces:
                time.sleep(pause)
                self.event("content_block_delta", index=0, delta={"type": "text_delta", "text": piece})
            self.event("content_block_stop", index=0)
            self.event("message_delta", delta={"stop_reason": stop, "stop_sequence": None}, usage={"output_tokens": 20})
            self.event("message_stop")
        except OSError:
            pass  # the app stopped waiting

    def event(self, type, **data):
        self.wfile.write(f"event: {type}\ndata: {json.dumps({'type': type, **data})}\n\n".encode())
        self.wfile.flush()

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
