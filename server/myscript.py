"""Handwriting to text with MyScript's iink REST batch API, the service the reMarkable itself
uses for "Convert to text" (through rmfakecloud, with the same keys).

Request and signature as MyScript documents them and rmfakecloud sends them
(rmfakecloud internal/hwr/client.go):
  POST https://cloud.myscript.com/api/v4.0/iink/batch
  headers: applicationKey, hmac = HMAC-SHA512(key = application key + HMAC key, body),
           Accept: application/vnd.myscript.jiix
  body:    {"xDPI", "yDPI", "contentType": "Text", "configuration": {"lang"},
            "strokeGroups": [{"strokes": [{"x": [...], "y": [...], "t": [...], "p": [...]}]}]}
  https://developer.myscript.com/doc/interactive-ink/4.1/web/rest/legacy-api
"""
import hashlib
import hmac
import json
import urllib.error
import urllib.request

URL = "https://cloud.myscript.com/api/v4.0/iink/batch"
JIIX = "application/vnd.myscript.jiix"


class MyScript:
    def __init__(self, app_key, hmac_key, lang="en_US", dpi=226):
        self.app_key, self.hmac_key, self.lang, self.dpi = app_key, hmac_key, lang, dpi

    @property
    def ready(self):
        return bool(self.app_key and self.hmac_key)

    def recognize(self, strokes):
        """strokes: [[(x, y, pressure 0..1), ...], ...] in the reMarkable's page units (226 per
        inch). Returns (text, words) where words is [(label, [candidates])]."""
        min_x = min(p[0] for s in strokes for p in s)
        min_y = min(p[1] for s in strokes for p in s)
        payload = []
        t = 0
        for s in strokes:
            xs, ys, ts, ps = [], [], [], []
            for x, y, pr in s:
                xs.append(round(x - min_x + 10, 1))
                ys.append(round(y - min_y + 10, 1))
                ts.append(t)
                ps.append(min(0.99, max(0.01, pr)))
                t += 10
            t += 200
            payload.append({"x": xs, "y": ys, "t": ts, "p": ps, "pointerType": "PEN"})
        body = json.dumps({
            "xDPI": self.dpi, "yDPI": self.dpi, "contentType": "Text",
            "configuration": {"lang": self.lang, "export": {"jiix": {"strokes": False}}},
            "strokeGroups": [{"strokes": payload}],
        }).encode()
        sig = hmac.new((self.app_key + self.hmac_key).encode(), body, hashlib.sha512).hexdigest()
        req = urllib.request.Request(URL, data=body, method="POST", headers={
            "Accept": JIIX, "Content-Type": "application/json",
            "applicationKey": self.app_key, "hmac": sig})
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                jiix = json.loads(r.read().decode("utf-8"))
        except urllib.error.HTTPError as e:
            raise RuntimeError(f"MyScript: HTTP {e.code} {e.read()[:200].decode('utf-8', 'replace')}")
        words = [(w.get("label", ""), w.get("candidates") or []) for w in jiix.get("words") or []]
        return (jiix.get("label") or "").strip(), words
