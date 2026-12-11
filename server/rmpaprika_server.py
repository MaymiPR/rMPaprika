"""rMPaprika Server: Paprika 4 groceries and pantry as pen-friendly pages on the reMarkable.

Phase 12: Paprika to reMarkable. Phase 13: reMarkable to Paprika.
  Every INTERVAL_SECONDS it asks Paprika whether groceries, lists, aisles or the pantry
  changed (one small status call). When they did, it draws one PDF, <REMARKABLE_FOLDER>/<DOC_NAME>:
    - the pantry first, every item with a box (ticking one will add it to your default
      grocery list, phase 13); out-of-stock items are grey
    - then one section per grocery list, default list first, items still to buy grouped
      by Paprika's aisles, and a "write new items here" area at the end
  and puts it on the reMarkable through rmfakecloud with rmapi.

  There is only ever one copy: a redraw replaces the PDF inside the same document (and
  its page list, when the number of pages changes) with rmpatch, so the document keeps
  its place, its ID and stays open on the reMarkable. Copies that share its name are moved
  to the reMarkable's trash.

  Paprika stays the master list. The page is only redrawn when the reMarkable copy has no
  marks on it, so nothing you wrote is wiped before it has been read (phase 13 reads it).

  Back from the reMarkable (phase 13), once the page has been still for MARK_SETTLE_SECONDS:
    - a tick in a grocery item's box, or a line through its name: purchased in Paprika
    - a tick in a pantry item's box: that item is added to your default grocery list
    - each line written in "write new items here": read with MyScript and added to that
      list; a line it can't read with confidence goes under "Check these" on the page,
      where a tick adds it as read and a line through it drops it
  Then the page is redrawn without your marks, so the next tick starts on a clean page.

  The same actions are offered as a small HTTP API (api.py) for a reMarkable app: read the
  lists, wait for changes, tick, move, add, read handwriting. API changes show at once
  and are sent to Paprika together after FLUSH_SECONDS.

  Paprika's servers refuse clients that ask too often (HTTP 429), so Paprika is asked as
  little as possible: every PAPRIKA_INTERVAL_SECONDS (at least 15) only while the app is
  open, every PAPRIKA_IDLE_SECONDS otherwise, and not at all for a while after a 429.
  Either number may be 0, which means "never by itself": the app's refresh button still asks.
"""
import hashlib
import io
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import time
import logging
import urllib.request
import uuid
import zipfile
from pathlib import Path

import api
import common_items
import pdf_page
from pdf_page import Entry, Section
from myscript import MyScript
from paprika import Paprika, PaprikaError, RateLimited

STATE_DIR = Path(os.environ.get("STATE_DIR", "/state"))
STATE_FILE = STATE_DIR / "state.json"
TOKEN_FILE = STATE_DIR / "paprika-token"
INTERVAL = int(os.environ.get("INTERVAL_SECONDS", "60"))
def seconds_setting(name, default, least):
    """A number of seconds from the environment; 0 or less means "never", otherwise at least `least`."""
    value = int(os.environ.get(name, default))
    return 0 if value <= 0 else max(least, value)


PAPRIKA_INTERVAL = seconds_setting("PAPRIKA_INTERVAL_SECONDS", "60", 15)   # while the app is open
PAPRIKA_IDLE = seconds_setting("PAPRIKA_IDLE_SECONDS", "900", 60)          # while nobody is looking
BACKOFF = 300        # after Paprika says "too many requests", wait this long (seconds)
FOLDER = os.environ.get("REMARKABLE_FOLDER", "rMPaprika").strip("/")
DOC_NAME = os.environ.get("DOC_NAME", "Pantry and groceries")
PANTRY_COLUMNS = int(os.environ.get("PANTRY_COLUMNS", "2"))
LIST_COLUMNS = int(os.environ.get("LIST_COLUMNS", "1"))
FONTS = os.environ.get("FONTS_DIR", "/app/fonts")
KUMA_PUSH_URL = os.environ.get("KUMA_PUSH_URL", "")
# An Uptime Kuma push monitor expects a heartbeat now and then, not every few seconds:
# push after a good run at most this often (set the monitor's heartbeat interval longer).
KUMA_PUSH_EVERY = float(os.environ.get("KUMA_PUSH_EVERY_SECONDS", "60"))
_last_push = [0.0]


def kuma_push():
    if KUMA_PUSH_URL and time.time() - _last_push[0] >= KUMA_PUSH_EVERY:
        try:
            urllib.request.urlopen(KUMA_PUSH_URL, timeout=10).close()
            _last_push[0] = time.time()
        except OSError as e:
            log(f"Uptime Kuma push failed: {e}")
# what in Paprika's status counters means the pages need drawing again
WATCH = ("groceries", "grocerylists", "groceryaisles", "pantry", "pantrylocations", "groceryingredients")
MARK_SETTLE = float(os.environ.get("MARK_SETTLE_SECONDS", "6"))
FLUSH_SECONDS = float(os.environ.get("FLUSH_SECONDS", "2"))      # taps are sent together after this
# The PDF page was the first way to use the lists on the reMarkable. The AppLoad app (remarkable/rmpaprika)
# replaced it, so it is off unless PDF_PAGE=1 asks for it.
PDF_PAGE = os.environ.get("PDF_PAGE", "0") in ("1", "true", "yes")
MYSCRIPT = MyScript(os.environ.get("MYSCRIPT_APPLICATION_KEY", ""), os.environ.get("MYSCRIPT_HMAC_KEY", ""),
                    os.environ.get("HANDWRITING_LANG", "en_US"))
# Where the PDF sits on the reMarkable's page, in its units (226 per inch, x = 0 in the middle),
# as measured for the notes service's ink: 0.4% wider than the 817-unit page, 1 unit down.
PDF_UNITS_WIDE = float(os.environ.get("PAGE_WIDTH", "817")) * float(os.environ.get("INK_PDF_SCALE", "1.004"))
PDF_OFFSET_Y = float(os.environ.get("INK_PDF_OFFSET_Y", "1.0"))
VERSION = "1.0.0"       # written by scripts/bump_version.py
LAYOUT_VERSION = 3   # 2: rows recorded for reading marks; 3: purchased shown, action rows
ACTION_TO_GROCERIES = "action:to-groceries"
ACTION_REMOVE = "action:remove"         # delete the ticked items of one section (the app only)
ACTION_TO_PANTRY = "action:to-pantry"   # bump when the drawing changes, to redraw once

running = True


def log(msg):
    print(time.strftime("%Y-%m-%d %H:%M:%S"), msg, flush=True)


def stop(*_):
    global running
    running = False


def load_state():
    try:
        return json.loads(STATE_FILE.read_text())
    except (OSError, ValueError):
        return {}


def save_state(state):
    tmp = STATE_FILE.with_suffix(".tmp")
    tmp.write_text(json.dumps(state, indent=1))
    tmp.replace(STATE_FILE)


# ---------- reMarkable (rmapi, as in the notes service) ----------

def rmapi(args, cwd=None, timeout=300):
    res = subprocess.run(["rmapi", "-ni", *args], cwd=cwd, capture_output=True,
                         text=True, timeout=timeout)
    if res.returncode != 0:
        raise RuntimeError(f"rmapi {' '.join(args)} failed: {res.stderr.strip()[-500:]}")
    return res.stdout


def remarkable_docs():
    """All documents named DOC_NAME in REMARKABLE_FOLDER (normally one). Makes the
    folder if it isn't there."""
    out = rmapi(["-json", "find", "/"])
    start = re.search(r"^\[", out, re.M)
    nodes = json.loads(out[start.start():]) if start else []
    folder = next((n for n in nodes if n.get("type") == "CollectionType" and n.get("name") == FOLDER
                   and not n.get("parent")), None)
    if folder is None:
        rmapi(["mkdir", "/" + FOLDER])
        log(f"reMarkable: made the folder {FOLDER}/")
        return []
    return [n for n in nodes if n.get("parent") == folder["id"] and n.get("name") == DOC_NAME
            and n.get("type") != "CollectionType"]


def download(node, tmp):
    """The document as files in `tmp`; returns the archive's file names."""
    rmapi(["get", "--id", node["id"]], cwd=tmp)
    archive = next(Path(tmp).glob("*.rmdoc"), None)
    if archive is None:
        raise RuntimeError("download produced no .rmdoc file")
    with zipfile.ZipFile(archive) as z:
        z.extractall(tmp)
        return z.namelist()


def rmpatch(doc_id, files):
    res = subprocess.run(["rmpatch", doc_id, *[f"{k}={v}" for k, v in files.items()]],
                         capture_output=True, text=True, timeout=300)
    if res.returncode != 0:
        raise RuntimeError(f"rmpatch failed: {res.stderr.strip()[-300:]}")


def next_idx(last):
    """A page order key that sorts after `last` (compared as plain strings), as in the
    notes service."""
    if not last:
        return "ba"
    if last[-1] < "z":
        return last[:-1] + chr(ord(last[-1]) + 1)
    return last + "b"


def replace_in_place(node, pdf_bytes, pages, state, expect=None):
    """Swap the PDF inside the existing document and fit its page list to `pages`.

    The page list (cPages in the .content file) is a CRDT: every value carries a
    timestamp "author:counter", and "uuids" says which device each author number is.
    The server adds itself as an author, points the first pages at the new PDF's pages,
    marks pages that are no longer needed as deleted and adds new ones at the end. Every
    page's .rm file (the marks on it) is removed, so the redrawn page starts clean."""
    doc_id = node["id"]
    with tempfile.TemporaryDirectory() as tmp:
        names = download(node, tmp)
        marks = {n: hashlib.sha1((Path(tmp) / n).read_bytes()).hexdigest()
                 for n in names if n.endswith(".rm")}
        if expect is not None and marks != expect:
            return False  # the page changed after it was read: don't wipe the new marks
        content_file = Path(tmp) / f"{doc_id}.content"
        content = json.loads(content_file.read_text())
        cp = content.get("cPages")
        if not isinstance(cp, dict) or not isinstance(cp.get("pages"), list):
            # A document the reMarkable hasn't opened yet still has rmapi's plain page list
            # ("pages", maybe "redirectionPageMap"); the reMarkable turns it into cPages the
            # first time it opens it. Fit the plain list to the new page count.
            ids = list(content.get("pages") or [])[:pages]
            ids += [str(uuid.uuid4()) for _ in range(pages - len(ids))]
            content["pages"] = ids
            if "redirectionPageMap" in content:
                content["redirectionPageMap"] = list(range(pages))
            cp = None
        if cp is not None:
            fit_cpages(cp, pages, state)
        content["pageCount"] = pages
        if "originalPageCount" in content:
            content["originalPageCount"] = pages
        if "sizeInBytes" in content:
            content["sizeInBytes"] = str(len(pdf_bytes))
        content_file.write_text(json.dumps(content, indent=4))
        pdf_file = Path(tmp) / "new.pdf"
        pdf_file.write_bytes(pdf_bytes)
        files = {f"{doc_id}.pdf": pdf_file, f"{doc_id}.content": content_file}
        files.update({name: "-" for name in names if name.endswith(".rm")})
        rmpatch(doc_id, files)
    return True


def fit_cpages(cp, pages, state):
    """Point the first pages of a cPages list at the new PDF's pages, mark the rest as
    deleted, and add pages at the end, all with the server's own CRDT timestamps."""
    state["author"] = state.get("author") or str(uuid.uuid4())
    authors = cp.setdefault("uuids", [])
    me = next((a["second"] for a in authors if a.get("first") == state["author"]), None)
    if me is None:
        me = max([a.get("second", 0) for a in authors] + [1]) + 1
        authors.append({"first": state["author"], "second": me})

    def clocks(value):
        if isinstance(value, dict):
            stamp = value.get("timestamp")
            if isinstance(stamp, str) and ":" in stamp:
                yield int(stamp.split(":")[1])
            for v in value.values():
                yield from clocks(v)
        elif isinstance(value, list):
            for v in value:
                yield from clocks(v)

    clock = [max(clocks(cp), default=0) + 1]

    def stamp():
        clock[0] += 1
        return f"{me}:{clock[0] - 1}"

    live = sorted((p for p in cp["pages"] if not (p.get("deleted") or {}).get("value")),
                  key=lambda p: (p.get("idx") or {}).get("value", ""))
    for i, page in enumerate(live):
        if i < pages:
            if (page.get("redir") or {}).get("value") != i:
                page["redir"] = {"timestamp": stamp(), "value": i}
        else:
            page["deleted"] = {"timestamp": stamp(), "value": 1}
    last = max(((p.get("idx") or {}).get("value", "") for p in cp["pages"]), default="")
    for i in range(len(live), pages):
        last = next_idx(last)
        t = stamp()
        cp["pages"].append({"id": str(uuid.uuid4()), "idx": {"timestamp": t, "value": last},
                            "redir": {"timestamp": t, "value": i}})


def trash(node):
    """Move a document to the reMarkable's trash, as deleting it on the reMarkable does, by
    giving it the parent "trash". A trashed document can still be restored there."""
    meta = {"visibleName": node.get("name"), "type": "DocumentType", "parent": "trash",
            "lastModified": str(int(time.time() * 1000)), "lastOpened": "0",
            "lastOpenedPage": 0, "pinned": False}
    with tempfile.TemporaryDirectory() as tmp:
        f = Path(tmp) / "meta.json"
        f.write_text(json.dumps(meta))
        rmpatch(node["id"], {f"{node['id']}.metadata": f})


def upload_new(pdf_bytes):
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / f"{DOC_NAME}.pdf"
        path.write_bytes(pdf_bytes)
        rmapi(["put", str(path), "/" + FOLDER])


def our_doc(state):
    """The PDF document, with any other copies of the same name moved to the trash."""
    docs = remarkable_docs()
    if not docs:
        return None
    keep = next((d for d in docs if d.get("id") == state.get("doc_id")), None) or \
        max(docs, key=lambda d: d.get("modifiedClient") or "")
    for d in docs:
        if d is not keep:
            trash(d)
            log(f"reMarkable: moved an extra copy of {FOLDER}/{DOC_NAME} to the trash")
    if keep.get("id") != state.get("doc_id"):
        state.update(doc_id=keep.get("id"), hash=None)
    return keep


# ---------- Paprika to pages ----------

def aisle_order(aisles):
    return {a.get("uid"): (a.get("order_flag") or 0, (a.get("name") or "").lower()) for a in aisles}


def group(entries_with_aisle, order):
    """[(aisle name, [Entry])], in Paprika's aisle order, unassigned last as "Other"."""
    groups = {}
    for aisle_uid, aisle_name, entry in entries_with_aisle:
        key = aisle_uid if aisle_uid in order else None
        name = aisle_name if key else "Other"
        groups.setdefault((key, name), []).append(entry)
    ordered = sorted(groups.items(), key=lambda kv: (kv[0][0] is None, order.get(kv[0][0], (0, kv[0][1]))))
    return [(name, sorted(es, key=lambda e: (e.checked, e.text.lower()))) for (_, name), es in ordered]


FETCHED = {}


class Fetched:
    """Paprika's data, kept between runs. Each part is downloaded again only when its own
    change counter moved, so one change on your phone costs one download, not five.

    Changes made here (a tick on the reMarkable) are applied to this copy at once and queued
    in `pending`; flush() sends the queue to Paprika in one upload per kind. Until Paprika
    confirms them, queued records are laid over anything downloaded meanwhile."""
    PARTS = {"grocery_lists": ("grocerylists",), "groceries": ("groceries",),
             "aisles": ("groceryaisles",), "pantry": ("pantry", "pantrylocations"),
             "ingredients": ("groceryingredients",)}

    def __init__(self, p):
        self.p, self.data, self.seen = p, {}, {}
        self.pending = {"groceries": {}, "pantry": {}}
        self.pending_since = None

    def refresh(self, counters, only=None):
        for part, keys in self.PARTS.items():
            if only and part not in only:
                continue
            now = tuple(counters.get(k) for k in keys)
            if part not in self.data or self.seen.get(part) != now or only:
                self.data[part] = getattr(self.p, part)()
                self.seen[part] = now
                if self.pending.get(part):
                    self.overlay(part, self.pending[part].values())
        return self

    def overlay(self, part, records):
        """Put changed records into the local copy: replace by uid, add new, drop deleted."""
        by_uid = {r["uid"]: r for r in self.data.get(part, [])}
        for r in records:
            if r.get("deleted"):
                by_uid.pop(r["uid"], None)
            else:
                by_uid[r["uid"]] = r
        self.data[part] = list(by_uid.values())

    def queue(self, part, records):
        records = list(records)
        if records:
            self.overlay(part, records)
            self.pending[part].update({r["uid"]: r for r in records})
            self.pending_since = self.pending_since or time.time()

    def flush(self):
        """Send everything queued. Returns True if something was sent."""
        sent = False
        for part, save in (("groceries", self.p.save_groceries), ("pantry", self.p.save_pantry)):
            if self.pending[part]:
                save(list(self.pending[part].values()))   # raises on failure: the queue is kept
                self.pending[part] = {}
                sent = True
        self.pending_since = None
        if sent:
            self.p.notify()                  # your phone fetches the change right away
        return sent

    def grocery_lists(self): return self.data["grocery_lists"]
    def groceries(self): return self.data["groceries"]
    def aisles(self): return self.data["aisles"]
    def pantry(self): return self.data["pantry"]
    def ingredients(self): return self.data.get("ingredients") or []


def build(p, state=None):
    lists = sorted(p.grocery_lists(), key=lambda g: (not g.get("is_default"), g.get("order_flag") or 0,
                                                     (g.get("name") or "").lower()))
    items = p.groceries()
    order = aisle_order(p.aisles())
    pantry = p.pantry()
    default = lists[0]["name"] if lists else "your grocery list"

    pantry_rows, out = [], 0
    for it in pantry:
        name = (it.get("ingredient") or "").strip()
        if not name:
            continue
        gone = not it.get("in_stock", True)
        out += gone
        pantry_rows.append((it.get("aisle_uid"), it.get("aisle") or "",
                            Entry(it["uid"], name, (it.get("quantity") or "").strip(), dim=gone)))
    actions = [Entry(ACTION_TO_GROCERIES, f"Move {out} out-of-stock item{'s' if out != 1 else ''} to {default}",
                     bold=True)] if out else []
    sections = [Section("pantry", "pantry", "Pantry",
                        "Tick when you run out; tick again to undo. Grey: out of stock.",
                        group(pantry_rows, order), columns=PANTRY_COLUMNS,
                        empty_text="The pantry is empty.", actions=actions)]
    for gl in lists:
        rows, bought = [], 0
        for it in items:
            if it.get("list_uid") != gl.get("uid"):
                continue
            name = (it.get("name") or it.get("ingredient") or "").strip()
            if not name:
                continue
            got = bool(it.get("purchased"))
            bought += got
            rows.append((it.get("aisle_uid"), it.get("aisle") or "",
                         Entry(it["uid"], name, (it.get("recipe") or "").strip(), checked=got)))
        n = len(rows) - bought
        groups = group(rows, order)
        review = ((state or {}).get("review") or {}).get(gl["uid"]) or []
        if review:
            groups.append(("Check these: tick to add, cross out to drop" if PDF_PAGE else "Check these",
                           [Entry(f"review:{r['id']}", f"{r['text']}?", "handwritten") for r in review]))
        actions = [Entry(ACTION_TO_PANTRY, f"Move {bought} purchased item{'s' if bought != 1 else ''} to the pantry",
                         bold=True)] if bought else []
        sections.append(Section("list", gl["uid"], gl.get("name") or "Groceries",
                                f"{n} item{'s' if n != 1 else ''} to buy. Tick when it's in the cart; "
                                "tick again to undo.",
                                groups, columns=LIST_COLUMNS, write_in=True,
                                empty_text="Nothing to buy.", actions=actions))
    return sections


def model_hash(sections):
    """What the pages show, without the timestamp, so a redraw only happens on a change."""
    data = [(s.key, s.title, s.subtitle, [(a.uid, a.text) for a in s.actions],
             [(g, [(e.uid, e.text, e.detail, e.dim, e.checked) for e in es]) for g, es in s.groups])
            for s in sections]
    return hashlib.sha1(json.dumps([LAYOUT_VERSION, PANTRY_COLUMNS, LIST_COLUMNS, data]).encode()).hexdigest()


# ---------- reMarkable to Paprika (phase 13) ----------

def page_strokes(node, tmp):
    """[(PDF page index, [stroke])] for every page with writing on it. A stroke is a list
    of (x, y, pressure 0..1) in PDF points from the page's top-left corner. Erasers and
    highlighters are left out."""
    import rmscene
    from rmscene import scene_items as si
    names = download(node, tmp)
    content = json.loads((Path(tmp) / f"{node['id']}.content").read_text())
    cp = (content.get("cPages") or {}).get("pages")
    if isinstance(cp, list):
        live = sorted((p for p in cp if not (p.get("deleted") or {}).get("value")),
                      key=lambda p: (p.get("idx") or {}).get("value", ""))
        order = [(p["id"], (p.get("redir") or {}).get("value")) for p in live]
    else:
        order = [(pid, i) for i, pid in enumerate(content.get("pages") or [])]
    skip = {si.Pen.ERASER, si.Pen.ERASER_AREA, si.Pen.HIGHLIGHTER_1, si.Pen.HIGHLIGHTER_2}
    k = pdf_page.PAGE_W / PDF_UNITS_WIDE
    signature = {n: hashlib.sha1((Path(tmp) / n).read_bytes()).hexdigest()
                 for n in names if n.endswith(".rm")}
    pages = []
    for page_id, index in order:
        name = f"{node['id']}/{page_id}.rm"
        if name not in names or index is None:
            continue
        raw = (Path(tmp) / name).read_bytes()
        strokes = []
        for item in rmscene.read_tree(io.BytesIO(raw)).walk():
            if isinstance(item, si.Line) and item.tool not in skip and item.points:
                strokes.append([((pt.x + PDF_UNITS_WIDE / 2) * k, (pt.y - PDF_OFFSET_Y) * k,
                                 pt.pressure / 255) for pt in item.points])
        if strokes:
            pages.append((index, strokes))
    return pages, signature


def classify(strokes, page):
    """Sort one page's strokes into ticks, crossings-out, written lines and the rest
    (the rest as short descriptions, for the log)."""
    ticks, strikes, lines, stray = set(), set(), {}, []
    row_h = page.get("row", pdf_page.ROW)
    area = page.get("write_area")
    for st in strokes:
        xs, ys = [p[0] for p in st], [p[1] for p in st]
        x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
        cx, cy, w, h = (x0 + x1) / 2, (y0 + y1) / 2, x1 - x0, y1 - y0
        if area and area[1] <= cy <= area[3] and area[0] - 10 <= cx <= area[2] + 10:
            lines.setdefault(int((cy - area[1]) // row_h), []).append(st)
            continue
        hit = None
        for b in page.get("boxes", []):
            r = b.get("row") or [b["box"][0], b["box"][1] - 5.5, b["box"][2] + 200, b["box"][3] + 5.5]
            if r[1] - 3 <= cy <= r[3] + 3 and r[0] - 12 <= cx <= r[2] + 12:
                hit = b
                break
        where = f"{w:.0f}x{h:.0f} pt at ({cx:.0f}, {cy:.0f})"
        if hit is None:
            stray.append(f"{where}, not on a row")
        elif w >= 20 and w >= 2 * h and h <= row_h * 0.9 and x1 > hit["box"][2] + 4:
            strikes.add((hit["section"], hit["uid"]))      # a line through the item
        elif x0 <= hit["box"][2] + 6 and w < 45 and h < row_h * 1.8:
            ticks.add((hit["section"], hit["uid"]))        # a mark in or at the box
        else:
            stray.append(f"{where}, on the row of {hit['uid'][:12]} but neither a tick nor a line through it")
    return ticks, strikes, lines, stray


CLEAR = re.compile(r"^[\w][\w .,'&/%()+-]*$")


def read_line(strokes):
    """(text, clear) for one written line."""
    text, _ = MYSCRIPT.recognize(strokes)
    text = re.sub(r"\s+", " ", text).strip(" .,;:-")
    letters = sum(ch.isalpha() for ch in text)
    return text, bool(text) and letters >= 2 and bool(CLEAR.match(text))


def new_item(name, list_uid, aisle="", aisle_uid=None, ingredient=None, quantity=""):
    return {"uid": str(uuid.uuid4()).upper(), "recipe_uid": None, "name": name, "order_flag": 0,
            "purchased": False, "aisle": aisle or "", "aisle_uid": aisle_uid,
            "ingredient": (ingredient or name).lower(), "recipe": None, "instruction": "",
            "quantity": quantity or "", "separate": False, "list_uid": list_uid}


def aisle_finder(p, groceries, pantry):
    """name -> (aisle name, aisle uid), the way the Paprika app files a new item: from its
    ingredient list first, then from how you filed the same thing before (on a list or in
    the pantry), and last from the server's own list of common groceries. Tries singular
    and plural forms, then the last word ("blood orange"). The log says which one decided."""
    aisles = {a.get("uid"): a.get("name") or "" for a in p.aisles()}
    known = {}
    for rec in list(groceries) + list(pantry):
        if rec.get("aisle_uid") in aisles:
            known.setdefault((rec.get("ingredient") or "").strip().lower(), rec["aisle_uid"])
    for ing in p.ingredients():
        if ing.get("aisle_uid") in aisles and not ing.get("deleted"):
            known[(ing.get("name") or "").strip().lower()] = ing["aisle_uid"]

    def forms(word):
        yield word
        if word.endswith("ies"):
            yield word[:-3] + "y"
        if word.endswith("es"):
            yield word[:-2]
        if word.endswith("s"):
            yield word[:-1]
        yield word + "s"
        yield word + "es"

    common = common_items.lookup(aisles)

    def find(name):
        name = name.strip().lower()
        for source, table in (("Paprika", known), ("the built-in list", common)):
            for candidate in (name, name.split()[-1] if name.split() else name):
                for form in forms(candidate):
                    if form in table:
                        log(f"rMPaprika: \"{name}\" filed under {aisles[table[form]]} (from {source})")
                        return aisles[table[form]], table[form]
        log(f"rMPaprika: \"{name}\" has no known aisle; Paprika will file it under its default")
        return "", None
    return find


def now_stamp():
    return time.strftime("%Y-%m-%d %H:%M:%S")


def apply_marks(p, state, ticks, strikes, writing, adds=(), fresh=True):
    """Send what was marked to Paprika, the way the Paprika app does it:
      - a ticked or crossed-out grocery item turns purchased, or back again
      - a ticked or crossed-out pantry item turns out of stock, or back in stock
      - "Move ... to <list>": out-of-stock pantry items go onto the default list and
        leave the pantry
      - "Move ... to the pantry": purchased items go into the pantry, in stock, and leave
        the list
      - "remove" (the app only): out-of-stock pantry items, or one list's purchased items,
        are deleted from Paprika without going anywhere
      - written lines and "Check these" as before
      - adds: [(list uid, name)] typed or already read
    `p` is the Paprika client. With fresh=True (marks read from the PDF page) the lists are
    downloaded first and the changes sent at once; with fresh=False (the API) the local
    copy is used and the changes are queued for the next flush.
    Returns a short summary for the log."""
    fetched = FETCHED.setdefault("f", Fetched(p))
    if fresh or "groceries" not in fetched.data:
        fetched.refresh({}, only=("groceries", "pantry"))
        for part in ("groceries", "pantry"):
            fetched.seen.pop(part, None)     # the counters will be read again on the next check
    groceries = {g["uid"]: dict(g) for g in fetched.groceries() if not g.get("deleted")}
    pantry = {it["uid"]: dict(it) for it in fetched.pantry() if not it.get("deleted")}
    lists = fetched.grocery_lists()
    default = next((g["uid"] for g in lists if g.get("is_default")), lists[0]["uid"] if lists else None)
    find_aisle = aisle_finder(fetched, groceries.values(), pantry.values())
    on_list = {(g.get("list_uid"), (g.get("name") or "").strip().lower())
               for g in groceries.values() if not g.get("purchased")}
    review = state.setdefault("review", {})
    g_out, p_out = {}, {}
    done = dict.fromkeys(("bought", "unbought", "out of stock", "back in stock", "added",
                          "moved to groceries", "moved to the pantry", "removed", "to check", "dropped"), 0)

    def add(name, list_uid, aisle=None, aisle_uid=None, ingredient=None, quantity=""):
        key = (list_uid, name.strip().lower())
        if not list_uid or key in on_list:
            return False
        if not aisle_uid:
            aisle, aisle_uid = find_aisle(ingredient or name)
        rec = new_item(name.strip(), list_uid, aisle, aisle_uid, ingredient, quantity)
        g_out[rec["uid"]] = rec
        on_list.add(key)
        return True

    marked = sorted(ticks | strikes)
    actions = [m for m in marked if m[1].startswith("action:")]
    for section, uid in marked:
        if uid.startswith("action:"):
            continue
        if uid.startswith("review:"):
            entry = next((r for r in review.get(section) or [] if r["id"] == uid[7:]), None)
            if entry is None:
                continue
            review[section].remove(entry)
            if (section, uid) in ticks:
                done["added"] += add(entry["text"], section)
            else:
                done["dropped"] += 1
        elif section == "pantry":
            item = pantry.get(uid)
            if item:
                item["in_stock"] = not item.get("in_stock", True)
                p_out[uid] = item
                done["back in stock" if item["in_stock"] else "out of stock"] += 1
        else:
            item = groceries.get(uid)
            if item:
                item["purchased"] = not item.get("purchased")
                g_out[uid] = item
                done["bought" if item["purchased"] else "unbought"] += 1

    for section, uid in actions:
        if uid == ACTION_TO_GROCERIES:
            for item in pantry.values():
                if not item.get("in_stock", True):
                    add(item.get("ingredient") or "", default, item.get("aisle"), item.get("aisle_uid"),
                        item.get("ingredient"), item.get("quantity") or "")
                    p_out[item["uid"]] = dict(item, deleted=True)
                    done["moved to groceries"] += 1
        elif uid == ACTION_TO_PANTRY:
            by_name = {(it.get("ingredient") or "").strip().lower(): it for it in pantry.values()}
            for item in list(groceries.values()):
                if item.get("list_uid") != section or not item.get("purchased"):
                    continue
                ing = (item.get("ingredient") or item.get("name") or "").strip()
                have = by_name.get(ing.lower())
                if have:                      # already in the pantry: back in stock
                    have = p_out.get(have["uid"], have)
                    have.update(in_stock=True, purchase_date=now_stamp())
                    p_out[have["uid"]] = have
                else:
                    aisle, aisle_uid = (item.get("aisle"), item.get("aisle_uid")) if item.get("aisle_uid") \
                        else find_aisle(ing)
                    new = {"uid": str(uuid.uuid4()).upper(), "ingredient": ing,
                           "quantity": item.get("quantity") or "", "aisle": aisle or "", "aisle_uid": aisle_uid,
                           "location_uid": None, "notes": "", "purchase_date": now_stamp(),
                           "expiration_date": None, "has_expiration": False, "in_stock": True}
                    p_out[new["uid"]] = new
                    by_name[ing.lower()] = new
                g_out[item["uid"]] = dict(item, deleted=True)
                done["moved to the pantry"] += 1
        elif uid == ACTION_REMOVE and section == "pantry":
            for item in pantry.values():
                if not item.get("in_stock", True):
                    p_out[item["uid"]] = dict(item, deleted=True)
                    done["removed"] += 1
        elif uid == ACTION_REMOVE:
            for item in groceries.values():
                if item.get("list_uid") == section and item.get("purchased"):
                    g_out[item["uid"]] = dict(item, deleted=True)
                    done["removed"] += 1

    for list_uid, lines in writing.items():
        for strokes in lines:
            if not MYSCRIPT.ready:
                log("rMPaprika: handwriting found, but MYSCRIPT_APPLICATION_KEY and MYSCRIPT_HMAC_KEY "
                    "aren't set, so it can't be read")
                break
            text, clear = read_line(strokes)
            if clear:
                done["added"] += add(text, list_uid)
            else:
                review.setdefault(list_uid, []).append({"id": uuid.uuid4().hex[:8], "text": text or "unreadable"})
                done["to check"] += 1

    for list_uid, name in adds:
        done["added"] += add(name, list_uid or default)

    fetched.queue("groceries", g_out.values())
    fetched.queue("pantry", p_out.values())
    if fresh:
        fetched.flush()
    save_state(state)
    return ", ".join(f"{v} {k}" for k, v in done.items() if v)


def change_item(p, section, uid, name=None, quantity=None, delete=False):
    """Rename one item, change its quantity, or delete it (the app's long press). The change
    is queued like a tick. Returns a short summary, or "" if the item is not there."""
    fetched = FETCHED.setdefault("f", Fetched(p))
    in_pantry = section == "pantry"
    records = fetched.pantry() if in_pantry else fetched.groceries()
    item = next((dict(r) for r in records if r.get("uid") == uid and not r.get("deleted")), None)
    if item is None or (not in_pantry and item.get("list_uid") != section):
        return ""
    if delete:
        item["deleted"] = True
        summary = "1 removed"
    else:
        if name and in_pantry:
            item["ingredient"] = name
        elif name:
            # Paprika keeps the line as written ("name") and what it is ("ingredient"). When
            # the two were the same, keep them the same; otherwise only the line changes.
            if (item.get("ingredient") or "").strip().lower() == (item.get("name") or "").strip().lower():
                item["ingredient"] = name.lower()
            item["name"] = name
        if quantity is not None:
            item["quantity"] = quantity
        summary = "1 changed"
    fetched.queue("pantry" if in_pantry else "groceries", [item])
    return summary


def check_marks(p, node, state):
    """'unsettled' while the reMarkable copy is still changing, 'applied' when marks were
    sent to Paprika (the page must be redrawn), otherwise 'none'."""
    stamp = f"{node.get('version')}|{node.get('modifiedClient')}"
    if stamp == state.get("read_stamp"):
        return "none"
    if stamp != state.get("seen_stamp"):
        state.update(seen_stamp=stamp, seen_at=time.time())
        return "unsettled"
    if time.time() - state.get("seen_at", 0) < MARK_SETTLE:
        return "unsettled"
    layout = state.get("layout") or []
    with tempfile.TemporaryDirectory() as tmp:
        pages, signature = page_strokes(node, tmp)
    ticks, strikes, writing, stray = set(), set(), {}, []
    for index, strokes in pages:
        if index >= len(layout):
            stray += [f"{len(strokes)} on a page the server didn't draw"]
            continue
        t, s_, lines, n = classify(strokes, layout[index])
        ticks |= t
        strikes |= s_
        stray += n
        for _, line in sorted(lines.items()):
            writing.setdefault(layout[index]["section"], []).append(line)
    state["read_stamp"] = stamp
    for d in stray[:5]:
        log(f"rMPaprika: mark not used: {d}")
    if not (ticks or strikes or writing):
        save_state(state)
        return "none"
    summary = apply_marks(p, state, ticks, strikes, writing)
    log(f"rMPaprika: from the reMarkable: {summary or 'nothing new for Paprika'}")
    state["marks_signature"] = signature
    return "applied"


# ---------- one run ----------

def paprika_interval(state):
    """PAPRIKA_INTERVAL_SECONDS, or longer if Paprika has asked for fewer requests."""
    return max(PAPRIKA_INTERVAL, state.get("paprika_interval", 0))


def paprika_due(state, now):
    """Is it time to ask Paprika whether anything changed? Only as often as someone can
    benefit: at the app's pace while the app is open (or the PDF page is in use), at the
    idle pace otherwise. A pace of 0 means never; a forced check (paprika_checked = 0, set
    by the app's refresh) goes through at any pace."""
    if now < state.get("paprika_pause_until", 0):
        return False
    checked = state.get("paprika_checked", 0)
    if not checked:
        return True
    watched = PDF_PAGE or api.watching()
    pace = paprika_interval(state) if (watched and PAPRIKA_INTERVAL) else (0 if watched else PAPRIKA_IDLE)
    if state.get("watched") != bool(watched):
        state["watched"] = bool(watched)
        log("The app is open: asking Paprika " + (f"every {pace}s" if pace else "only on refresh") if watched
            else "The app is closed: asking Paprika " + (f"every {pace}s" if pace else "only when it opens again"))
    return bool(pace) and now - checked >= pace


EASE_AFTER = 1800    # seconds without a 429 before asking a little more often again


def ease_off(state, now):
    """After a 429 the server asks Paprika less often. Undo that 15 s at a time, one step for
    every EASE_AFTER seconds that pass without another 429, back down to PAPRIKA_INTERVAL."""
    slowed = state.get("paprika_interval", 0)
    if slowed <= PAPRIKA_INTERVAL:
        return
    since = max(state.get("paprika_pause_until", 0), state.get("paprika_eased", 0))
    if now - since >= EASE_AFTER:
        state["paprika_interval"] = max(PAPRIKA_INTERVAL, slowed - 15)
        state["paprika_eased"] = now
        save_state(state)
        log(f"No complaints from Paprika for a while; asking every {paprika_interval(state)}s again")


def run_once(p, state):
    f = FETCHED.setdefault("f", Fetched(p))
    now = time.time()
    if not f.data or paprika_due(state, now):
        state["paprika_checked"] = now
        ease_off(state, now)
        status = p.status()
        counters = {k: status.get(k) for k in WATCH}
        if not f.data or counters != state.get("counters"):
            f.refresh(counters)              # downloads only the lists whose counter moved
            state["counters"] = counters
            save_state(state)
    if not f.data:
        return

    node = our_doc(state) if PDF_PAGE else None
    marks = check_marks(p, node, state) if node is not None and state.get("layout") else "none"
    if marks == "unsettled":
        return  # you may still be writing; nothing is redrawn under your pen
    forced = marks == "applied"

    sections = build(f, state)
    h = model_hash(sections)
    api.publish(sections, h)                 # what the reMarkable app shows
    if not PDF_PAGE or (not forced and node is not None and h == state.get("hash")):
        return

    pdf, layout = pdf_page.render(sections)
    if node is None:
        upload_new(pdf)
        node = our_doc(state)
        what = "sent"
    else:
        if not replace_in_place(node, pdf, len(layout), state, state.get("marks_signature") if forced else None):
            log("rMPaprika: you wrote more while the page was being updated; reading it again first")
            state["read_stamp"] = None
            save_state(state)
            return
        what = "updated"
    counts = ", ".join(f"{s.title}: {sum(len(es) for _, es in s.groups)}" for s in sections)
    log(f"rMPaprika: {what} {FOLDER}/{DOC_NAME} ({len(layout)} page{'s' if len(layout) != 1 else ''}; {counts})")
    state.update(hash=h, layout=layout, marks_signature=None,
                 doc_id=node.get("id") if node else None, sent=time.time())
    save_state(state)


def tick(p, state):
    """Once a second: send queued changes when they have waited FLUSH_SECONDS, so a run of
    taps becomes one upload."""
    f = FETCHED.get("f")
    if f and f.pending_since and time.time() - f.pending_since >= FLUSH_SECONDS \
            and time.time() >= state.get("paprika_pause_until", 0):
        f.flush()                            # the next regular check picks up the new counters


def too_many(state):
    """Paprika said HTTP 429: back off, and from now on ask 15 s less often (up to 2 min)."""
    state["paprika_pause_until"] = time.time() + BACKOFF
    state["paprika_interval"] = min(120, paprika_interval(state) + 15)
    save_state(state)
    log(f"Paprika says too many requests; leaving it alone for {BACKOFF // 60} minutes, "
        f"then asking every {state['paprika_interval']}s")


def main():
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    email, password = os.environ.get("PAPRIKA_EMAIL"), os.environ.get("PAPRIKA_PASSWORD")
    if not email or not password:
        sys.exit("PAPRIKA_EMAIL and PAPRIKA_PASSWORD are missing (they belong in .env)")
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    pdf_page.register_fonts(FONTS)
    p = Paprika(email, password, TOKEN_FILE, log)
    state = load_state()
    logging.getLogger("rmscene").setLevel(logging.ERROR)   # "newer format" notes on 3.29 pages
    pace = lambda n: f"every {n}s" if n else "only on refresh"
    log(f"rMPaprika Server {VERSION} started: Paprika {pace(paprika_interval(state) if PAPRIKA_INTERVAL else 0)} while the app "
        f"is open, {pace(PAPRIKA_IDLE)} otherwise, "
        + (f"page {FOLDER}/{DOC_NAME}" if PDF_PAGE else "no PDF page"))
    api.start(sys.modules[__name__], p, state)
    while running:
        try:
            with api.LOCK:
                run_once(p, state)
            kuma_push()
        except RateLimited:
            too_many(state)
        except (PaprikaError, RuntimeError, OSError, ValueError) as e:
            log(f"Run failed: {e}")
        for _ in range(INTERVAL):
            if not running:
                break
            time.sleep(1)
            try:
                with api.LOCK:
                    tick(p, state)
            except RateLimited:
                too_many(state)
            except (PaprikaError, OSError) as e:
                log(f"Sending to Paprika failed, will try again: {e}")
    log("rMPaprika Server stopped")


if __name__ == "__main__":
    main()
