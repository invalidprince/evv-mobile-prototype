#!/usr/bin/env python3
"""Build 129 — staging proxy for the Seizure Log card screenshots.

    EVV_MOBILE_TOKEN=<staging mv1 token, e.g. S220> python3 docs/seizure-card-check/proxy.py 8767

* POST /api/login               -> answered locally with EVV_MOBILE_TOKEN (nothing upstream).
* POST /api/web-session/handoff -> forwarded to STAGING (mints the one-time 60 s web token
                                   the card's tap uses; the only thing it writes is that token).
* every GET                     -> forwarded to STAGING with cookies; redirects are NOT followed,
                                   Location is made relative and Set-Cookie loses 'Secure' so the
                                   in-app web view (http://127.0.0.1) keeps the session.
* every other method            -> 403 locally. No seizure log, visit or anything else is written.
"""
import http.server, json, os, re, sys, time, urllib.request, urllib.error

UPSTREAM = "https://d2vx4uq6k3g4bo.cloudfront.net"
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8767
TOKEN = os.environ["EVV_MOBILE_TOKEN"]
STAFF = {"id": os.environ.get("EVV_STAFF_ID", "S220"), "name": os.environ.get("EVV_STAFF_NAME", "Staging Staff"),
         "email": "staging-staff@example.invalid", "department": "", "departmentName": ""}
PASS = ("authorization", "accept", "user-agent", "cookie", "content-type", "accept-language")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):
        return None


OPENER = urllib.request.build_opener(NoRedirect)


class H(http.server.BaseHTTPRequestHandler):
    def _send(self, code, body, headers):
        self.send_response(code)
        for k, v in headers:
            kl = k.lower()
            if kl in ("transfer-encoding", "connection", "content-length", "content-encoding"):
                continue
            if kl == "location":
                v = v.replace(UPSTREAM, "")
            if kl == "set-cookie":
                v = re.sub(r";\s*Secure", "", v, flags=re.I)
            self.send_header(k, v)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _forward(self, data=None):
        req = urllib.request.Request(UPSTREAM + self.path, data=data, method=self.command, headers={
            k: v for k, v in self.headers.items() if k.lower() in PASS})
        try:
            r = OPENER.open(req, timeout=30)
            code, body, hdrs = r.status, r.read(), r.headers.items()
        except urllib.error.HTTPError as e:
            code, body, hdrs = e.code, e.read(), e.headers.items()
        self._send(code, body, hdrs)
        sys.stderr.write(f"{self.command} {re.sub(r'token=[^&]+', 'token=***', self.path)} -> {code}\n")
        sys.stderr.flush()

    def do_GET(self):
        self._forward()

    def _write(self):
        n = int(self.headers.get("Content-Length") or 0)
        data = self.rfile.read(n) if n else b""
        p = self.path.split("?")[0].rstrip("/")
        if p == "/api/login":
            body = {"token": TOKEN, "tokenExpiresAt": int(time.time() * 1000) + 3600_000, "staff": STAFF}
            return self._send(200, json.dumps(body).encode(), [("Content-Type", "application/json")])
        if p == "/api/web-session/handoff":
            return self._forward(data)
        sys.stderr.write(f"REFUSED {self.command} {self.path}\n"); sys.stderr.flush()
        self._send(403, json.dumps({"error": "read-only proxy"}).encode(), [("Content-Type", "application/json")])

    do_POST = do_PUT = do_PATCH = do_DELETE = _write

    def log_message(self, *a):
        pass


http.server.ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
