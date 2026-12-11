"""A small HTTP API for the rMPaprika Server, for a reMarkable app (or anything else on the tailnet).

It listens inside the container on API_PORT (default 8080); nothing is published. Caddy
serves it on the proxy network under a hostname of yours, so it gets the real certificate.
Every request except /api/health needs the header  Authorization: Bearer <RMPAPRIKA_API_TOKEN>.
Without RMPAPRIKA_API_TOKEN in the environment the API stays off.

  GET  /api/health                     {"ok": true}; no login; for monitors
  GET  /api/state                      the pantry and lists as the app should draw them
  GET  /api/state?version=V&wait=25    the same, but waits up to 25 s until it differs from V
                                       (long polling: the app asks again as soon as it answers)
  POST /api/toggle  {"section", "uid"}           tick or untick an item
                                                 section: "pantry" or a list's uid
                                                 optional "value": true or false sets the tick
                                                 instead of flipping it, so a request that is
                                                 sent twice does no harm
  POST /api/edit    {"section", "uid", "name", "quantity"}   rename an item and/or change its
                                                 quantity; either may be left out
  POST /api/delete  {"section", "uid"}           delete one item for good
  POST /api/move    {"from"}                     "pantry": out-of-stock items to the default list
                                                 a list's uid: its purchased items to the pantry
  POST /api/remove  {"from"}                     delete the ticked items for good: "pantry": the
                                                 out-of-stock items; a list's uid: its purchased items
  POST /api/add     {"list", "name"}             add a typed item ("list" may be null: default list)
  POST /api/write   {"list", "strokes"}          read one handwritten line with MyScript and add it;
                                                 strokes: [[[x, y, pressure 0..1], ...], ...]
  POST /api/review  {"list", "id", "accept"}     settle a line that could not be read with confidence
  POST /api/refresh {}                           ask Paprika now instead of waiting for the next
                                                 regular check (at most once every 5 s)

Every POST answers with {"ok", "summary", "state"}; the change shows in "state" at once and
is sent to Paprika a moment later, together with any other taps (see Fetched.flush).

Uses only the standard library (http.server), as its documentation describes:
https://docs.python.org/3/library/http.server.html
"""
import hmac
import json
import os
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

LOCK = threading.RLock()                 # one thing at a time touches Paprika's data and the state
CHANGED = threading.Condition()          # wakes long-polling requests when the model changes
MODEL = {"version": None, "sections": []}
# KITCHEN_API_TOKEN is the name this setting had before the project was called rMPaprika.
TOKEN = os.environ.get("RMPAPRIKA_API_TOKEN") or os.environ.get("KITCHEN_API_TOKEN", "")
PORT = int(os.environ.get("API_PORT", "8080"))
MAX_BODY = 2_000_000
CTX = {}                                 # bridge module, Paprika client, state: set by start()


def publish(sections, version):
    """Called by the server whenever it has built the pages' content."""
    if version == MODEL["version"]:
        return
    data = [{"key": s.key, "kind": s.kind, "title": s.title, "subtitle": s.subtitle, "write_in": s.write_in,
             "actions": [{"uid": a.uid, "text": a.text} for a in s.actions],
             "groups": [{"name": name, "items": [{"uid": e.uid, "text": e.text, "detail": e.detail,
                                                  "dim": e.dim, "checked": e.checked} for e in entries]}
                        for name, entries in s.groups]} for s in sections]
    with CHANGED:
        MODEL.update(version=version, sections=data)
        CHANGED.notify_all()


def snapshot():
    f = CTX["bridge"].FETCHED.get("f")
    state = CTX["state"]
    return {"version": MODEL["version"], "sections": MODEL["sections"],
            "sending": bool(f and f.pending_since),
            "paprika_paused_until": state.get("paprika_pause_until", 0)}


def act(ticks=(), adds=(), writing=None, drop=()):
    """Run one change through the server's own rules, then publish the new model."""
    bridge, p, state = CTX["bridge"], CTX["p"], CTX["state"]
    with LOCK:
        f = bridge.FETCHED.get("f")
        if not f or not f.data:
            raise ApiError(503, "the server has not read Paprika yet; try again in a moment")
        summary = bridge.apply_marks(p, state, set(ticks), set(drop), writing or {}, adds=adds, fresh=False)
        sections = bridge.build(f, state)
        publish(sections, bridge.model_hash(sections))
        if summary:
            bridge.log(f"rMPaprika: from the app: {summary}")
        return {"ok": True, "summary": summary, "state": snapshot()}


def ticked(section, uid):
    """True or False for an item as the model shows it; None if it is not there."""
    for s in MODEL["sections"]:
        if s["key"] != section:
            continue
        for g in s["groups"]:
            for it in g["items"]:
                if it["uid"] == uid:
                    return it["dim"] if s["kind"] == "pantry" else it["checked"]
    return None


def change(section, uid, name, quantity, delete):
    bridge, p, state = CTX["bridge"], CTX["p"], CTX["state"]
    with LOCK:
        f = bridge.FETCHED.get("f")
        if not f or not f.data:
            raise ApiError(503, "the server has not read Paprika yet; try again in a moment")
        summary = bridge.change_item(p, section, uid, name, quantity, delete)
        if not summary:
            raise ApiError(404, "no such item")
        sections = bridge.build(f, state)
        publish(sections, bridge.model_hash(sections))
        bridge.log(f"rMPaprika: from the app: {summary}")
        return {"ok": True, "summary": summary, "state": snapshot()}


class ApiError(Exception):
    def __init__(self, status, message):
        super().__init__(message)
        self.status, self.message = status, message


def need(body, key, kind=str, optional=False):
    value = body.get(key)
    if value is None and optional:
        return None
    if not isinstance(value, kind) or (kind is str and not value.strip()):
        raise ApiError(400, f'"{key}" is missing or has the wrong type')
    return value


def known_section(section):
    if section != "pantry" and section not in {s["key"] for s in MODEL["sections"]}:
        raise ApiError(404, "no such list")
    return section


def strokes_of(body):
    raw = need(body, "strokes", list)
    out = []
    for stroke in raw[:400]:
        points = [(float(pt[0]), float(pt[1]), float(pt[2]) if len(pt) > 2 else 0.5)
                  for pt in stroke[:5000] if isinstance(pt, list) and len(pt) >= 2]
        if points:
            out.append(points)
    if not out:
        raise ApiError(400, '"strokes" has no points')
    return out


def handle_post(path, body):
    bridge = CTX["bridge"]
    if path == "/api/toggle":
        section, uid = known_section(need(body, "section")), need(body, "uid")
        wanted = need(body, "value", bool, optional=True)
        if wanted is not None and ticked(section, uid) in (wanted, None):
            return {"ok": True, "summary": "", "state": snapshot()}     # already so, or gone
        return act(ticks=[(section, uid)])
    if path in ("/api/edit", "/api/delete"):
        section, uid = known_section(need(body, "section")), need(body, "uid")
        name = need(body, "name", optional=True)
        quantity = body.get("quantity")
        if quantity is not None and not isinstance(quantity, str):
            raise ApiError(400, '"quantity" has the wrong type')
        return change(section, uid, name.strip()[:120] if name else None,
                      quantity.strip()[:60] if quantity is not None else None, path == "/api/delete")
    if path == "/api/move":
        source = known_section(need(body, "from"))
        action = bridge.ACTION_TO_GROCERIES if source == "pantry" else bridge.ACTION_TO_PANTRY
        return act(ticks=[(source, action)])
    if path == "/api/remove":
        return act(ticks=[(known_section(need(body, "from")), bridge.ACTION_REMOVE)])
    if path == "/api/add":
        target = need(body, "list", optional=True)
        return act(adds=[(known_section(target) if target else None, need(body, "name").strip()[:120])])
    if path == "/api/write":
        if not bridge.MYSCRIPT.ready:
            raise ApiError(503, "MYSCRIPT_APPLICATION_KEY and MYSCRIPT_HMAC_KEY are not set")
        target = known_section(need(body, "list"))
        return act(writing={target: [strokes_of(body)]})
    if path == "/api/review":
        key = (known_section(need(body, "list")), "review:" + need(body, "id"))
        return act(ticks=[key]) if need(body, "accept", bool) else act(drop=[key])
    if path == "/api/refresh":
        return refresh()
    raise ApiError(404, "no such address")


SEEN = {"at": 0.0}        # when the app last asked for anything
WATCH_WINDOW = 90         # seconds; the app's long poll comes back at least every 25 s


def watching():
    """True while an app is open: it has asked for something in the last WATCH_WINDOW seconds."""
    return time.time() - SEEN["at"] < WATCH_WINDOW


REFRESH_EVERY = 5        # seconds; a second request inside this window just gets the current state


def refresh():
    """Check Paprika now, whatever the regular pace is. This is for "I just changed something
    on my phone" and for the moment the app opens."""
    bridge, p, state = CTX["bridge"], CTX["p"], CTX["state"]
    with LOCK:
        now = time.time()
        if now < state.get("paprika_pause_until", 0):
            raise ApiError(429, "Paprika asked for a pause; it will be checked again when that ends")
        if now - state.get("paprika_checked", 0) >= REFRESH_EVERY:
            state["paprika_checked"] = 0
            try:
                bridge.run_once(p, state)
            except bridge.RateLimited:
                bridge.too_many(state)
                raise ApiError(429, "Paprika says too many requests; leaving it alone for a few minutes")
            except (bridge.PaprikaError, OSError) as e:
                raise ApiError(502, f"could not reach Paprika: {e}")
        return {"ok": True, "summary": "", "state": snapshot()}


class Handler(BaseHTTPRequestHandler):
    server_version = "rmpaprika"
    protocol_version = "HTTP/1.1"

    def log_message(self, *args):        # the server's own log lines are enough
        pass

    def reply(self, status, payload):
        data = json.dumps(payload).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def allowed(self):
        given = self.headers.get("Authorization", "")
        return given.startswith("Bearer ") and hmac.compare_digest(given[7:].strip().encode(), TOKEN.encode())

    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        if url.path == "/api/health":
            return self.reply(200, {"ok": True})
        if not self.allowed():
            return self.reply(401, {"ok": False, "error": "missing or wrong token"})
        if url.path != "/api/state":
            return self.reply(404, {"ok": False, "error": "no such address"})
        SEEN["at"] = time.time()
        query = urllib.parse.parse_qs(url.query)
        version = (query.get("version") or [None])[0]
        try:
            wait = min(55.0, max(0.0, float((query.get("wait") or ["0"])[0])))
        except ValueError:
            wait = 0.0
        if version and wait:
            with CHANGED:
                CHANGED.wait_for(lambda: MODEL["version"] != version, timeout=wait)
            SEEN["at"] = time.time()
        self.reply(200, snapshot())

    def do_POST(self):
        if not self.allowed():
            return self.reply(401, {"ok": False, "error": "missing or wrong token"})
        try:
            length = int(self.headers.get("Content-Length") or 0)
            if length > MAX_BODY:
                raise ApiError(413, "request too large")
            body = json.loads(self.rfile.read(length) or b"{}")
            if not isinstance(body, dict):
                raise ApiError(400, "the body must be a JSON object")
            self.reply(200, handle_post(urllib.parse.urlsplit(self.path).path, body))
        except ApiError as e:
            self.reply(e.status, {"ok": False, "error": e.message})
        except (ValueError, TypeError, IndexError):
            self.reply(400, {"ok": False, "error": "the body is not valid JSON for this address"})
        except Exception as e:           # a bug or an outside failure must not kill the thread silently
            CTX["bridge"].log(f"API error on {self.path}: {e}")
            self.reply(500, {"ok": False, "error": "the server hit an error; see its log"})


def start(bridge, p, state):
    CTX.update(bridge=bridge, p=p, state=state)
    if not TOKEN:
        bridge.log("API: off (RMPAPRIKA_API_TOKEN is not set)")
        return None
    if len(TOKEN) < 32:
        bridge.log("API: off (RMPAPRIKA_API_TOKEN is shorter than 32 characters)")
        return None
    server = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    server.daemon_threads = True
    threading.Thread(target=server.serve_forever, name="api", daemon=True).start()
    bridge.log(f"API: listening on port {PORT} inside the container")
    return server
