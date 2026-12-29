import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def respond(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_POST(self):
        body = self.rfile.read(int(self.headers.get("Content-Length", "0")))
        if self.path != "/token":
            self.respond(404, {"error": "unknown fixture endpoint"})
            return

        fields = parse_qs(body.decode())
        if (
            self.headers.get_content_type() == "application/x-www-form-urlencoded"
            and fields.get("client_id") == ["oauth-test"]
        ):
            self.respond(200, {"access_token": "oauth-test", "expires_in": 60})
        else:
            self.respond(401, {"error": "invalid_client"})


ThreadingHTTPServer(("0.0.0.0", 8080), Handler).serve_forever()
