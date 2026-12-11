"""A small client for Paprika's Cloud Sync API (unofficial, as tested by tools/paprika_check.py).

Endpoints and record shapes come from the community's notes:
  - aarons22/paprika-tools, API_REFERENCE.md and openapi.yaml
  - smartflutist661/paprika (groceries, pantry, notify, login user agent)
Groceries, grocery lists and aisles use /api/v2/sync/; Paprika 4 keeps the pantry on
/api/v3/sync/. Writes are a gzip-compressed JSON array in the multipart field "data".
"""
import base64
import gzip
import json
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

API = "https://www.paprikaapp.com/api"
UA = "Paprika 3/3.8.2 (com.hindsightlabs.paprika.ios.v3; build:71; iOS 18.1.1) Alamofire/5.2.2"


class PaprikaError(RuntimeError):
    pass


class RateLimited(PaprikaError):
    """HTTP 429: Paprika wants fewer requests for a while."""


def _decode(raw):
    if raw[:2] == b"\x1f\x8b":
        raw = gzip.decompress(raw)
    return json.loads(raw.decode("utf-8")) if raw else {}


class Paprika:
    def __init__(self, email, password, token_file, log=print):
        self.email, self.password = email, password
        self.token_file = token_file
        self.log = log
        try:
            self.token = token_file.read_text().strip() or None
        except OSError:
            self.token = None

    # ---------- plumbing ----------

    def _send(self, method, path, data=None, headers=None, auth=True):
        h = {"User-Agent": UA}
        if auth:
            h["Authorization"] = f"Bearer {self.token}"
        h.update(headers or {})
        for attempt in range(1, 5):
            req = urllib.request.Request(API + path, data=data, headers=h, method=method)
            try:
                with urllib.request.urlopen(req, timeout=60) as r:
                    return r.status, _decode(r.read())
            except urllib.error.HTTPError as e:
                if e.code >= 500 and attempt < 4:
                    time.sleep(5 * attempt)
                    continue
                return e.code, {"error": e.read()[:300].decode("utf-8", "replace")}
            except (TimeoutError, urllib.error.URLError, ConnectionError) as e:
                if attempt == 4:
                    raise PaprikaError(f"no answer from Paprika for {path}: {e}")
                time.sleep(5 * attempt)

    def login(self):
        form = urllib.parse.urlencode({"email": self.email, "password": self.password}).encode()
        basic = base64.b64encode(f"{self.email}:{self.password}".encode()).decode()
        status, body = self._send("POST", "/v1/account/login/", data=form, auth=False, headers={
            "Content-Type": "application/x-www-form-urlencoded",
            "Authorization": f"Basic {basic}"})
        token = (body.get("result") or {}).get("token") if isinstance(body, dict) else None
        if not token:
            raise PaprikaError(f"Paprika login failed (HTTP {status})")
        self.token = token
        self.token_file.write_text(token)
        self.token_file.chmod(0o600)
        self.log("Paprika: logged in")

    def call(self, method, path, data=None, headers=None):
        """A request with the cached token, logging in again once if it has expired."""
        if not self.token:
            self.login()
        status, body = self._send(method, path, data, headers)
        if status == 401:
            self.login()
            status, body = self._send(method, path, data, headers)
        if status == 429:
            raise RateLimited(f"{method} {path}: HTTP 429")
        if status != 200:
            raise PaprikaError(f"{method} {path}: HTTP {status} {body.get('error', '')[:120]}")
        return body.get("result")

    def get(self, path):
        return self.call("GET", path)

    def upload(self, path, records):
        boundary = uuid.uuid4().hex
        payload = gzip.compress(json.dumps(list(records)).encode("utf-8"))
        body = (f"--{boundary}\r\nContent-Disposition: form-data; name=\"data\"; filename=\"data\"\r\n"
                "Content-Type: application/octet-stream\r\n\r\n").encode() + payload + \
            f"\r\n--{boundary}--\r\n".encode()
        return self.call("POST", path, data=body,
                         headers={"Content-Type": f"multipart/form-data; boundary={boundary}"})

    # ---------- what the server uses ----------

    def status(self):
        return self.get("/v2/sync/status/") or {}

    def grocery_lists(self):
        return self.get("/v2/sync/grocerylists/") or []

    def groceries(self):
        return self.get("/v2/sync/groceries/") or []

    def aisles(self):
        return self.get("/v2/sync/groceryaisles/") or []

    def pantry(self):
        return self.get("/v3/sync/pantry/") or []

    def ingredients(self):
        """Paprika's own ingredient-to-aisle list, the one the app uses to file new items."""
        return self.get("/v2/sync/groceryingredients/") or []

    def save_groceries(self, records):
        return self.upload("/v2/sync/groceries/", records)

    def save_pantry(self, records):
        """Whole pantry records; "deleted": true removes one (Paprika 4 keeps the pantry
        on v3, as aarons22/paprika-tools verified)."""
        return self.upload("/v3/sync/pantry/", records)

    def notify(self):
        """Ask the apps to fetch changes now instead of on their next sync."""
        return self.call("POST", "/v2/sync/notify/", data=b"", headers={"Content-Length": "0"})
