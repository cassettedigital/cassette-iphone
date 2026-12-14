# hub-front.py <listen-port> <navidrome-port> <log> : the test music server's front. Forwards every call to the
# speed check's own Navidrome, answers / itself, refuses redirects, and logs each call (endpoint, id, size, bytes,
# time) so the judge can count cover requests on a relaunch (board #1378). From the 12-10 audit's rig.
import http.server, socketserver, urllib.request, urllib.parse, urllib.error, time, sys

PORT, ND, LOG = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):
        return None


opener = urllib.request.build_opener(NoRedirect)


class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _go(self):
        u = urllib.parse.urlparse(self.path)
        q = urllib.parse.parse_qs(u.query)
        t0 = time.time()
        if u.path in ("/", ""):
            self.send_response(200)
            self.send_header("Content-Length", "2")
            self.end_headers()
            self.wfile.write(b"ok")
            code, n = 200, 2
        else:
            n_in = int(self.headers.get("Content-Length") or 0)
            body = self.rfile.read(n_in) if n_in else None
            req = urllib.request.Request(f"http://127.0.0.1:{ND}" + self.path, data=body, method=self.command,
                                         headers={k: v for k, v in self.headers.items()
                                                  if k.lower() not in ("host", "content-length", "connection")})
            try:
                r = opener.open(req, timeout=60)
                b, code, hdrs = r.read(), r.status, r.headers
            except urllib.error.HTTPError as e:
                b, code, hdrs = e.read(), e.code, e.headers
            self.send_response(code)
            for k, v in hdrs.items():
                if k.lower() not in ("transfer-encoding", "connection", "content-length"):
                    self.send_header(k, v)
            self.send_header("Content-Length", str(len(b)))
            self.end_headers()
            self.wfile.write(b)
            n = len(b)
        t = time.time()
        ep = u.path.rsplit("/", 1)[-1]
        extra = " ".join(f"{k}={q[k][0]}" for k in ("id", "size", "type", "offset", "count") if k in q)
        with open(LOG, "a") as f:
            f.write(f"{t:.3f} {self.command} {ep} {extra} -> {code} {n}B {int((t - t0) * 1000)}ms\n")

    do_GET = _go
    do_POST = _go
    do_HEAD = _go

    def log_message(self, *a):
        pass


class T(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True


T(("127.0.0.1", PORT), H).serve_forever()
