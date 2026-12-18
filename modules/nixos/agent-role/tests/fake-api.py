"""A stand-in for R2 (path-style S3 GET/PUT) and the few Cloudflare DNS calls
agent-host makes, for the agent-role tests. Objects and records live in
memory; the port it bound is written to argv[1]."""

import json
import sys
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

objects = {}
records = {}
for i, (name, rtype, content, proxied) in enumerate(json.loads(sys.argv[2])):
    records[f"r{i}"] = {
        "id": f"r{i}",
        "name": name,
        "type": rtype,
        "content": content,
        "proxied": proxied,
    }


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def reply(self, code, body=b"", ctype="application/json"):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def cf(self, method):
        url = urllib.parse.urlparse(self.path)
        q = dict(urllib.parse.parse_qsl(url.query))
        parts = url.path.split("/")[3:]
        if parts == ["dump"]:
            return self.reply(200, json.dumps(records).encode())
        if parts == ["zones"]:
            return self.reply(200, json.dumps({"result": [{"id": "z1"}]}).encode())
        if parts[2:] == ["dns_records"]:
            found = [
                r
                for r in records.values()
                if r["name"] == q.get("name") and r["type"] == q.get("type")
            ]
            return self.reply(200, json.dumps({"result": found}).encode())
        if method == "PATCH" and parts[2] == "dns_records":
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            records[parts[3]].update(body)
            return self.reply(200, json.dumps({"result": records[parts[3]]}).encode())
        return self.reply(404, b"{}")

    def do_GET(self):
        if self.path.startswith("/client/v4/"):
            return self.cf("GET")
        if "Authorization" not in self.headers:
            return self.reply(403, b"unsigned")
        if self.path in objects:
            return self.reply(200, objects[self.path])
        return self.reply(404, b"NoSuchKey", "text/plain")

    def do_PUT(self):
        if "Authorization" not in self.headers:
            return self.reply(403, b"unsigned")
        objects[self.path] = self.rfile.read(int(self.headers["Content-Length"]))
        return self.reply(200)

    def do_PATCH(self):
        return self.cf("PATCH")


server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
with open(sys.argv[1], "w") as f:
    f.write(str(server.server_address[1]))
server.serve_forever()
