#!/usr/bin/env python3
"""The fixture anchor: a local stand-in for a publisher's anchor origin.

QA/UAT infrastructure, not a product component. It serves the files under
uat/anchor/www/ over http (GET, HEAD) and accepts the publisher ceremony's
two writes (POST the envelope bytes, PUT the pointer) by writing the request
body to the matching file under www/. Every request is logged to stdout, so
a transcript can prove what the ceremony asked.

The bearer token is accepted from any value: the fixture is a local practice
anchor, and the token machinery is the real ceremony's, not this server's.
Run:  python3 fixture_anchor.py <port> <www-dir>   (logs to stdout)
"""

import http.server
import os
import sys


class FixtureAnchor(http.server.BaseHTTPRequestHandler):
    www = "."

    def _path_for(self):
        # Strip the query, normalise, and refuse anything that walks out.
        path = self.path.split("?", 1)[0]
        parts = [p for p in path.split("/") if p not in ("", ".")]
        if any(p == ".." for p in parts):
            return None
        return os.path.join(self.www, *parts)

    def _send_body(self, status, body):
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        self._read(write=False)

    def do_HEAD(self):
        self._read(write=False)

    def do_POST(self):
        self._read(write=True)

    def do_PUT(self):
        self._read(write=True)

    def _read(self, write):
        target = self._path_for()
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length) if length else b""
        print(f"{self.command} {self.path} -> {target}", flush=True)
        if target is None:
            self._send_body(400, b'{"reason":"refused"}')
            return
        if write:
            os.makedirs(os.path.dirname(target), exist_ok=True)
            with open(target, "wb") as handle:
                handle.write(body)
            self._send_body(201, b'{"placed":true}')
            return
        if os.path.isfile(target):
            with open(target, "rb") as handle:
                self._send_body(200, handle.read())
        else:
            self._send_body(404, b'{"reason":"not found"}')

    def log_message(self, fmt, *args):
        pass  # requests are logged by _read; silence the default stderr noise


def main():
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 18940
    www = sys.argv[2] if len(sys.argv) > 2 else "www"
    FixtureAnchor.www = os.path.abspath(www)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", port), FixtureAnchor)
    print(f"fixture anchor on 127.0.0.1:{port} serving {FixtureAnchor.www}", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()