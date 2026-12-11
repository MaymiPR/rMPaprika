#!/usr/bin/env python3
"""Paprika 4 API gate test (plan phase 7, run before the rMPaprika Server is built).

Paprika has no official API. This uses the same Cloud Sync endpoints as the apps, as
documented by the community:
  - aarons22/paprika-tools, API_REFERENCE.md and openapi.yaml
    https://github.com/aarons22/paprika-tools
  - smartflutist661/paprika (groceries, pantry, notify)
    https://github.com/smartflutist661/paprika
  - Matt Steele's gist https://gist.github.com/mattdsteele/7386ec363badfdeaad05a418b9a1f30a

What it does, in order:
  1. logs in (POST /api/v1/account/login/) and keeps the token in memory only
  2. reads the sync status counters, the grocery lists, the grocery items and the pantry
  3. adds one test item to your default grocery list, marks it purchased, then not
     purchased, then tries to delete it, checking each step by reading the list again
  4. asks your apps to refresh (POST /api/v2/sync/notify/)

It needs PAPRIKA_EMAIL and PAPRIKA_PASSWORD in the environment and only the Python
standard library. It never prints the password or the token.
"""
import base64
import gzip
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid

API = "https://www.paprikaapp.com/api"
# Paprika has refused logins from unknown clients before, so log in as the iOS app does
# (the user agent smartflutist661/paprika uses). After login the token is enough.
UA = "Paprika 3/3.8.2 (com.hindsightlabs.paprika.ios.v3; build:71; iOS 18.1.1) Alamofire/5.2.2"
TEST_NAME = "rMPaprika test item (safe to delete)"

results = []


def check(name, ok, detail=""):
    results.append((name, ok))
    print(f"[{'PASS' if ok else 'FAIL'}] {name}" + (f": {detail}" if detail else ""))


def decode(raw):
    if raw[:2] == b"\x1f\x8b":          # some responses come back gzip-compressed
        raw = gzip.decompress(raw)
    return json.loads(raw.decode("utf-8"))


def request(method, path, token=None, data=None, headers=None):
    h = {"User-Agent": UA}
    if token:
        h["Authorization"] = f"Bearer {token}"
    h.update(headers or {})
    for attempt in range(1, 5):
        req = urllib.request.Request(API + path, data=data, headers=h, method=method)
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                return r.status, decode(r.read())
        except urllib.error.HTTPError as e:
            if e.code >= 500 and attempt < 4:
                print(f"       (HTTP {e.code} from Paprika, trying again)")
                time.sleep(5 * attempt)
                continue
            body = e.read()[:300].decode("utf-8", "replace")
            return e.code, {"error": body}
        except (TimeoutError, urllib.error.URLError, ConnectionError) as e:
            if attempt == 4:
                raise
            print(f"       (no answer from Paprika: {e}; trying again in {5 * attempt} s)")
            time.sleep(5 * attempt)


def login(email, password):
    form = urllib.parse.urlencode({"email": email, "password": password}).encode()
    basic = base64.b64encode(f"{email}:{password}".encode()).decode()
    status, body = request("POST", "/v1/account/login/", data=form, headers={
        "Content-Type": "application/x-www-form-urlencoded",
        "Authorization": f"Basic {basic}"})
    token = (body.get("result") or {}).get("token") if isinstance(body, dict) else None
    return status, token


def upload(path, token, records):
    """POST records the way the apps do: a gzip-compressed JSON array in the multipart
    field "data"."""
    boundary = uuid.uuid4().hex
    payload = gzip.compress(json.dumps(records).encode("utf-8"))
    body = (f"--{boundary}\r\nContent-Disposition: form-data; name=\"data\"; filename=\"data\"\r\n"
            f"Content-Type: application/octet-stream\r\n\r\n").encode() + payload + \
           f"\r\n--{boundary}--\r\n".encode()
    return request("POST", path, token, data=body,
                   headers={"Content-Type": f"multipart/form-data; boundary={boundary}"})


def find(token, uid):
    status, body = request("GET", "/v2/sync/groceries/", token)
    return next((g for g in body.get("result", []) if g.get("uid") == uid), None)


def wait_for(token, uid, purchased, seconds=30):
    """Read the item back until it shows the expected state, for up to `seconds`:
    Paprika's servers can take a moment before a change is visible."""
    end = time.time() + seconds
    while True:
        time.sleep(3)
        now = find(token, uid)
        if (now is not None and now.get("purchased") is purchased) or time.time() > end:
            return now


def main():
    email, password = os.environ.get("PAPRIKA_EMAIL"), os.environ.get("PAPRIKA_PASSWORD")
    if not email or not password:
        sys.exit("Set PAPRIKA_EMAIL and PAPRIKA_PASSWORD first (see the .env step).")

    status, token = login(email, password)
    check("log in", bool(token), f"HTTP {status}")
    if not token:
        sys.exit(1)

    status, body = request("GET", "/v2/sync/status/", token)
    check("read sync status", status == 200 and "result" in body,
          ", ".join(f"{k} {v}" for k, v in sorted((body.get("result") or {}).items())))

    status, body = request("GET", "/v2/sync/grocerylists/", token)
    lists = body.get("result") or []
    check("read grocery lists", status == 200 and bool(lists), f"{len(lists)} list(s)")
    for gl in sorted(lists, key=lambda g: g.get("order_flag") or 0):
        print(f"       - {gl.get('name')}{'  (default)' if gl.get('is_default') else ''}")
    default = next((g for g in lists if g.get("is_default")), lists[0] if lists else None)

    status, body = request("GET", "/v2/sync/groceries/", token)
    items = body.get("result") or []
    check("read grocery items", status == 200, f"{len(items)} item(s), "
          f"{sum(1 for g in items if not g.get('purchased'))} still to buy")
    for g in items[:10]:
        print(f"       - {g.get('name')}{'  (purchased)' if g.get('purchased') else ''}")

    pantry, used = None, None
    for version in ("v3", "v2"):        # Paprika 4 keeps the pantry on v3; v2 also answered
        status, body = request("GET", f"/{version}/sync/pantry/", token)
        if status == 200 and isinstance(body.get("result"), list):
            pantry, used = body["result"], version
            break
    check("read pantry", pantry is not None,
          f"{len(pantry)} item(s) via {used}" if pantry is not None else f"HTTP {status}")
    if pantry:
        print("       fields:", ", ".join(sorted(pantry[0])))

    if not default:
        sys.exit("No grocery list found, so the write test can't run.")
    item = {"uid": str(uuid.uuid4()).upper(), "recipe_uid": None, "name": TEST_NAME,
            "order_flag": 0, "purchased": False, "aisle": "", "ingredient": TEST_NAME.lower(),
            "recipe": None, "instruction": "", "quantity": "", "separate": False,
            "list_uid": default["uid"]}
    print(f"\nWrite test on the list \"{default.get('name')}\":")
    status, body = upload("/v2/sync/groceries/", token, [item])
    got = wait_for(token, item["uid"], False)
    check("add a test item", status == 200 and got is not None, f"HTTP {status}")
    if got is None:
        sys.exit(1)
    got["purchased"] = True
    status, body = upload("/v2/sync/groceries/", token, [got])
    now = wait_for(token, item["uid"], True)
    check("mark it purchased", status == 200 and now is not None and now.get("purchased") is True)
    got = now or got
    # Unticking again: try the v2 path the docs give, then v3 (Paprika 4 moved some
    # lists there), and say which one Paprika accepted.
    got["purchased"] = False
    unticked = None
    for version in ("v2", "v3"):
        status, body = upload(f"/{version}/sync/groceries/", token, [got])
        now = wait_for(token, item["uid"], False)
        seen = "gone" if now is None else f"purchased={now.get('purchased')}"
        print(f"       untick via {version}: HTTP {status}, answer {json.dumps(body)[:80]}, then {seen}")
        if now is not None and now.get("purchased") is False:
            unticked = version
            break
    check("mark it not purchased", unticked is not None, f"via {unticked}" if unticked else "")
    got = find(token, item["uid"]) or got
    got["purchased"] = True
    got["deleted"] = True
    status, body = upload("/v2/sync/groceries/", token, [got])
    time.sleep(5)
    gone = find(token, item["uid"]) is None
    print(f"[INFO] delete the test item: {'it is gone' if gone else 'not supported; it stays ticked as purchased, so delete it in the app'}")

    status, body = request("POST", "/v2/sync/notify/", token, data=b"",
                           headers={"Content-Length": "0"})
    print(f"[INFO] ask the apps to refresh: HTTP {status}")

    failed = [n for n, ok in results if not ok]
    print("\nGATE PASSED: Paprika answers as the server expects." if not failed
          else f"\nGATE FAILED: {', '.join(failed)}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
