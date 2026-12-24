"""Stand-ins for the services an app talks to. `run` starts this beside the tests.

SMTP on port 1025. HTTP on port 8025:
  GET /mail?to=ADDRESS   messages received for an address, oldest first
"""

import email
import email.policy
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

from aiosmtpd.controller import Controller

messages = []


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
        self.send_error(404)

    def json(self, body, status=200):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *_):
        pass


if __name__ == "__main__":
    Controller(Mail(), hostname="127.0.0.1", port=1025).start()
    ThreadingHTTPServer(("127.0.0.1", 8025), Http).serve_forever()
