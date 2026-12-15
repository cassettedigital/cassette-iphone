# standin-cloud.py <port> <log> <radio-catalog.json> [mode file] : the speed check's stand-in for the Cassette cloud.
# The probe build sends every call for cassette.digital, www.cassette.digital and media.cassette.digital here
# (PerfCloudStandIn in Amperfy/PerfProbe.swift), with the host it was meant for in X-Speed-Host, so a speed run never
# reaches the real cloud. Answers what a signed-in phone asks at launch with fixed, empty-ish answers, the radio
# catalog from a fixture, and any picture with a generated one. Logs every call with its host, so the judge can count
# calls to the bare cassette.digital (board #1493). Nothing here is anyone's data.
# The mode file, when the speed check writes one, changes how the radio routes answer for one launch (ios-speed.sh
# `radio_mode`): "slow" answers what's on four seconds late, like a slow network; "fail-after-first <n>" answers the
# first read of each station, then fails every later one, as a phone that drops off the network would see;
# "catalog-fail-first <n>" fails the first read of the radio catalog and answers every later one; "cards <first>
# [names] [until] <n>" answers the first read of each station with <first> (fails, show: a show alone, song: "First
# song") and every later one with "Second song" (with the show's end an hour away if until), and with names the
# on-now route names "Second song" at every station: the On now cards' own launches (board #1573). In those two modes
# every read after a station's first (Radio's own) answers half a second late, as a phone's network does: answered at
# once, a card's change lands before Radio's first frame and no check can see it. "samename <n>" sends the catalog
# with every station's network named as the station is (KEXP's own case: no network line on its card). "stale <n>"
# answers the first read of each station with a song, or every other station a show ending thirty seconds later, and
# fails every later read half a second late: a card left saying either once its window or its show is over.
import http.server, socketserver, json, time, sys, zlib, struct, hashlib, urllib.parse, os, base64

PORT, LOG, CATALOG = int(sys.argv[1]), sys.argv[2], sys.argv[3]
MODE_FILE = sys.argv[4] if len(sys.argv) > 4 else None
# The catalog as the cloud sends it: each station's mark with its ladder reference beside its plain address
# (apps/cassette/src/lib/radio/picture-refs.ts), which the fixture, a copy of the app's bundled catalog, lacks.
_catalog = json.load(open(CATALOG))
for _s in _catalog.get("stations", []):
    if _s.get("image"):
        _b64 = base64.urlsafe_b64encode(_s["image"].encode()).decode().rstrip("=")
        _s["imageRef"] = {"src": f"https://media.cassette.digital/i/{{rung}}/x/{_b64}", "kind": "station"}
catalog = json.dumps(_catalog).encode()
catalog_samename = json.dumps(dict(_catalog, stations=[
    dict(s, sourceLabel=s.get("name", "")) for s in _catalog.get("stations", [])
])).encode()
pictures = {}
answered = set()


def mode():
    try:
        return open(MODE_FILE).read().split() if MODE_FILE else []
    except OSError:
        return []


def picture(path, side=480):
    """A PNG `side` px square (480 unless asked), one colour per path with a few bands, so each address is its own
    picture."""
    if (path, side) in pictures:
        return pictures[(path, side)]
    h = hashlib.sha1(path.encode()).digest()
    rows = []
    for y in range(side):
        band = (y // 60) % 2
        r, g, b = (h[0] ^ (band * 40)) & 255, (h[1] ^ (band * 40)) & 255, (h[2] ^ (band * 40)) & 255
        rows.append(b"\x00" + bytes((r, g, b)) * side)
    raw = zlib.compress(b"".join(rows), 6)

    def chunk(kind, data):
        c = struct.pack(">I", len(data)) + kind + data
        return c + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)

    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", side, side, 8, 2, 0, 0, 0)) + chunk(b"IDAT", raw) + chunk(b"IEND", b"")
    pictures[(path, side)] = png
    return png


def now():
    return time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())


class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def _send(self, body, code=200, kind="application/json", cache=None):
        if not isinstance(body, (bytes, bytearray)):
            body = json.dumps(body).encode()
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        if cache:
            self.send_header("Cache-Control", cache)
        self.end_headers()
        self.wfile.write(body)

    def _log(self):
        host = self.headers.get("X-Speed-Host") or "-"
        auth = "bearer" if self.headers.get("Authorization") else "anon"
        with open(LOG, "a") as f:
            f.write(f"{time.time():.3f} {host} {self.command} {self.path.split('?')[0]} {auth}\n")

    def do_GET(self):
        self._log()
        p = urllib.parse.urlparse(self.path).path
        if p.startswith("/radio-art/"):
            # As www.cassette.digital serves them: fresh for no time, so a phone asks again every time.
            return self._send(picture(p), kind="image/png", cache="public, max-age=0, must-revalidate")
        if p.startswith("/i/") or p.startswith("/playlist-covers/") \
                or p.rsplit(".", 1)[-1].lower() in ("png", "jpg", "jpeg", "webp"):
            return self._send(picture(p), kind="image/png", cache="public, max-age=2592000, immutable")
        if p.startswith("/api/covers/mix/"):
            # A mood mix's drawn cover, at the size it is asked (s=): the mix page's speed screen (board #1574).
            q = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
            side = max(64, min(1200, int((q.get("s") or ["480"])[0])))
            return self._send(picture(p, side), kind="image/png", cache="public, max-age=86400")
        if p == "/api/radio/catalog":
            m = mode()
            if m[:1] == ["catalog-fail-first"] and (tuple(m), "catalog") not in answered:
                answered.add((tuple(m), "catalog"))
                return self._send({"error": "stand-in: down"}, code=503)
            return self._send(catalog_samename if m[:1] == ["samename"] else catalog, cache="public, max-age=300")
        if p == "/api/radio/on-now" and mode()[:1] == ["cards"] and "names" in mode():
            names = {st["slug"]: {"artist": "An artist", "title": "Second song"}
                     for st in _catalog.get("stations", []) if st.get("slug")}
            return self._send({"at": now(), "stations": names})
        if p == "/api/radio/on-now":
            return self._send({"stations": [], "fetchedAt": now()})
        if p == "/api/radio/now-playing":
            m = mode()
            if m[:1] == ["slow"]:
                time.sleep(4)
            if m[:1] == ["cards"]:
                station = (urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query).get("station") or [""])[0]
                if (tuple(m), station) not in answered:
                    answered.add((tuple(m), station))
                    if m[1] == "fails":
                        return self._send({"error": "stand-in: down"}, code=503)
                    if m[1] == "show":
                        return self._send({"fetchedAt": now(), "show": {"name": "A show", "host": "A host"}})
                    return self._send({"fetchedAt": now(), "show": {"name": "A show", "host": "A host"},
                                       "track": {"artist": "An artist", "title": "First song"}})
                time.sleep(0.5)
                show = {"name": "A show", "host": "A host"}
                if "until" in m:
                    show["until"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + 3600))
                return self._send({"fetchedAt": now(), "show": show,
                                   "track": {"artist": "An artist", "title": "Second song"}})
            if m[:1] == ["stale"]:
                station = (urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query).get("station") or [""])[0]
                if (tuple(m), station) in answered:
                    time.sleep(0.5)
                    return self._send({"error": "stand-in: down"}, code=503)
                answered.add((tuple(m), station))
                if sum(1 for k in answered if k[0] == tuple(m)) % 2 == 0:
                    ends = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(time.time() + 30))
                    return self._send({"fetchedAt": now(), "show": {"name": "A show", "host": "A host", "until": ends}})
                return self._send({"fetchedAt": now(), "show": {"name": "A show", "host": "A host"},
                                   "track": {"artist": "An artist", "title": "A song"}})
            if m[:1] == ["fail-after-first"]:
                station = (urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query).get("station") or [""])[0]
                if (tuple(m), station) in answered:
                    time.sleep(0.5)
                    return self._send({"error": "stand-in: down"}, code=503)
                answered.add((tuple(m), station))
            return self._send({"fetchedAt": now(), "show": {"name": "A show", "host": "A host"},
                               "track": {"artist": "An artist", "title": "A song"}})
        if p.startswith("/api/radio/station/"):
            return self._send({"live": {"show": {"name": "A show"}}, "recent": [], "similar": []})
        if p == "/api/sync/account":
            return self._send({"serverMode": True})
        if p.startswith("/api/player/devices/"):
            return self._send({"mac": {"lanHostname": "speed-mac", "lastSeenAt": now(), "lastSyncAt": now()},
                               "albums": 160, "tracks": 960})
        if p == "/api/sync/intents":
            return self._send({"intents": []})
        if p.startswith("/api/sync/devices/") and p.endswith("/artwork"):
            # The artwork manifest. The real cloud lists every album the phone owns; one entry that matches none of
            # the test library's albums is enough for the phone to count the manifest as read, and only then does
            # its owned-album cover backfill run (IntentExecutor.backfillOwnedAlbumCovers) and fetch every owned
            # album's cover from the music server, as on a person's phone. Answered with nothing, the backfill never
            # ran, and the check opened Albums with only Home's dozen covers on the phone: it measured first-ever
            # downloads from the computer, not the decode a used phone does (board #1573, 2026-12-15).
            return self._send({"albums": [{"artist_name": "ios-speed", "album_name": "ios-speed stand-in",
                                           "content_version": "0"}]})
        if p in ("/api/saves",):
            return self._send({"version": 2, "total": 0, "saves": []})
        if p == "/api/sync/playlists":
            return self._send({"playlists": []})
        return self._send({})

    def _write(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n:
            self.rfile.read(n)
        self._log()
        return self._send({"ok": True})

    do_POST = _write
    do_PUT = _write
    do_PATCH = _write
    do_DELETE = _write

    def log_message(self, *a):
        pass


class T(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True


T(("127.0.0.1", PORT), H).serve_forever()
