"""Draw the pantry and grocery lists as one PDF: the pantry first, then one section per grocery list.

The page is the size of the reMarkable's screen (Paper Pro Move: 91.8 x 163.2 mm), so it
shows edge to edge without zooming, like the notes sent by the notes service. Rows have
a fixed height and every tick box has a known place; render() returns those places
(the layout) so the ticks you make on the reMarkable can be read back later (phase 13).

Coordinates in the layout are PDF points from the page's top-left corner.
"""
import io
import time
from dataclasses import dataclass, field

from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.pdfgen import canvas

PAGE_W, PAGE_H = 91.8 * mm, 163.2 * mm
MARGIN_X, MARGIN_TOP, MARGIN_BOTTOM = 16, 20, 24
ROW = 21                 # row height: 7.4 mm, a comfortable target for a pen tick
BOX = 10                 # tick box side, 3.5 mm
GUTTER = 10
INK, GREY, LIGHT = (0, 0, 0), (0.45, 0.45, 0.45), (0.72, 0.72, 0.72)
MIN_WRITE_LINES = 5


@dataclass
class Entry:
    uid: str
    text: str
    detail: str = ""
    dim: bool = False     # drawn grey (a pantry item that is out of stock)
    checked: bool = False # drawn ticked and crossed out (a purchased grocery item)
    bold: bool = False    # an action row


@dataclass
class Section:
    kind: str             # "pantry" or "list"
    key: str              # list uid, or "pantry"
    title: str
    subtitle: str
    groups: list          # [(aisle name, [Entry])]
    columns: int = 1
    write_in: bool = False
    empty_text: str = ""
    actions: list = field(default_factory=list)   # [Entry]: full-width rows under the title


@dataclass
class Page:
    section: str
    boxes: list = field(default_factory=list)       # [{"uid", "section", "box": [x0, y0, x1, y1]}]
    write_area: list = None                          # [x0, y0, x1, y1]


def register_fonts(fonts_dir):
    pdfmetrics.registerFont(TTFont("Sans", f"{fonts_dir}/NotoSans-Regular.ttf"))
    pdfmetrics.registerFont(TTFont("Sans-Bold", f"{fonts_dir}/NotoSans-Bold.ttf"))


def fit(text, font, size, width):
    """The text, shortened with an ellipsis if it is wider than `width`."""
    if pdfmetrics.stringWidth(text, font, size) <= width:
        return text
    while text and pdfmetrics.stringWidth(text + "…", font, size) > width:
        text = text[:-1]
    return text.rstrip() + "…"


class Writer:
    def __init__(self, stamp):
        self.buf = io.BytesIO()
        self.c = canvas.Canvas(self.buf, pagesize=(PAGE_W, PAGE_H))
        self.c.setTitle("rMPaprika")
        self.stamp = stamp
        self.pages = []
        self.page = None

    def y(self, top):
        """reportlab measures from the bottom; the layout measures from the top."""
        return PAGE_H - top

    def new_page(self, section):
        if self.page is not None:
            self.footer()
            self.c.showPage()
        self.page = Page(section)
        self.pages.append(self.page)

    def footer(self):
        c = self.c
        c.setFont("Sans", 6.5)
        c.setFillColorRGB(*LIGHT)
        c.drawString(MARGIN_X, 12, f"Updated {self.stamp}")

    def text(self, x, top, s, font="Sans", size=10.5, colour=INK):
        self.c.setFont(font, size)
        self.c.setFillColorRGB(*colour)
        self.c.drawString(x, self.y(top), s)

    def box(self, x, top, entry, section, row):
        c = self.c
        c.setLineWidth(0.9)
        c.setStrokeColorRGB(*(LIGHT if entry.dim else INK))
        c.roundRect(x, self.y(top + BOX), BOX, BOX, 1.6, stroke=1, fill=0)
        if entry.checked:
            c.setStrokeColorRGB(*GREY)
            c.setLineWidth(1.3)
            p = c.beginPath()
            p.moveTo(x + 2, self.y(top + 5.2))
            p.lineTo(x + 4.2, self.y(top + 7.8))
            p.lineTo(x + 8.4, self.y(top + 2.2))
            c.drawPath(p, stroke=1, fill=0)
        self.page.boxes.append({"uid": entry.uid, "section": section,
                                "box": [round(x, 2), round(top, 2), round(x + BOX, 2), round(top + BOX, 2)],
                                "row": [round(v, 2) for v in row]})

    def finish(self):
        self.footer()
        self.c.save()
        return self.buf.getvalue()


def heading(w, sec, continued):
    top = MARGIN_TOP
    if continued:
        w.text(MARGIN_X, top + 11, f"{sec.title} (continued)", "Sans-Bold", 11, GREY)
        return top + 24
    w.text(MARGIN_X, top + 17, sec.title, "Sans-Bold", 18)
    top += 25
    if sec.subtitle:
        w.text(MARGIN_X, top + 8, fit(sec.subtitle, "Sans", 7.5, PAGE_W - 2 * MARGIN_X), "Sans", 7.5, GREY)
        top += 14
    return top + 4


def draw_entry(w, e, section, x, top, width):
    w.box(x, top + (ROW - BOX) / 2, e, section, (x, top, x + width, top + ROW))
    tx = x + BOX + 7
    room = width - BOX - 7
    colour = LIGHT if (e.dim or e.checked) else INK
    font = "Sans-Bold" if e.bold else "Sans"
    size = 9.5 if e.bold else 10.5
    name = fit(e.text, font, size, room)
    w.text(tx, top + ROW / 2 + 3.8, name, font, size, colour)
    used = pdfmetrics.stringWidth(name, font, size)
    if e.checked:
        w.c.setStrokeColorRGB(*GREY)
        w.c.setLineWidth(0.7)
        w.c.line(tx - 1, w.y(top + ROW / 2), tx + used + 1, w.y(top + ROW / 2))
    if e.detail and room - used > 24:
        w.text(tx + used + 5, top + ROW / 2 + 3.8, fit(e.detail, "Sans", 8, room - used - 5), "Sans", 8, GREY)


def draw_section(w, sec):
    cols = max(1, sec.columns)
    col_w = (PAGE_W - 2 * MARGIN_X - GUTTER * (cols - 1)) / cols
    bottom = PAGE_H - MARGIN_BOTTOM
    rows = []                                   # ("aisle", name) or ("item", Entry)
    for name, entries in sec.groups:
        if entries:
            rows.append(("aisle", name))
            rows += [("item", e) for e in entries]

    w.new_page(sec.key)
    top0 = heading(w, sec, False)
    for a in sec.actions:                       # full-width action rows under the title
        draw_entry(w, a, sec.key, MARGIN_X, top0, PAGE_W - 2 * MARGIN_X)
        top0 += ROW
    if sec.actions:
        top0 += 4
    col, top = 0, top0
    if not rows and sec.empty_text:
        w.text(MARGIN_X, top + 12, sec.empty_text, "Sans", 10, GREY)
        top += ROW
    i, aisle = 0, None
    while i < len(rows):
        kind, value = rows[i]
        if kind == "aisle":
            aisle = value
        # an aisle heading never sits alone at the bottom of a column
        need = ROW * (2 if kind == "aisle" else 1)
        if top + need > bottom:
            col += 1
            if col >= cols:
                w.new_page(sec.key)
                top0 = heading(w, sec, True)
                col = 0
            top = top0
            if kind == "item" and aisle:
                rows.insert(i, ("aisle", aisle))   # repeat the aisle at the top of the column
            continue
        x = MARGIN_X + col * (col_w + GUTTER)
        if kind == "aisle":
            w.text(x, top + 14, value.upper(), "Sans-Bold", 7.5, GREY)
            w.c.setStrokeColorRGB(*LIGHT)
            w.c.setLineWidth(0.5)
            w.c.line(x, w.y(top + 17), x + col_w, w.y(top + 17))
        else:
            draw_entry(w, value, sec.key, x, top, col_w)
        top += ROW
        i += 1

    if sec.write_in:
        # the write-in area runs across the page: start below the lowest column used
        top = top if col == 0 or cols == 1 else bottom
        if (bottom - top) // ROW < MIN_WRITE_LINES + 1:
            w.new_page(sec.key)
            top = heading(w, sec, True)
        w.text(MARGIN_X, top + 14, "WRITE NEW ITEMS HERE", "Sans-Bold", 7.5, GREY)
        top += ROW
        area_top = top
        w.c.setStrokeColorRGB(*LIGHT)
        w.c.setLineWidth(0.5)
        while top + ROW <= bottom:
            top += ROW
            w.c.line(MARGIN_X, w.y(top), PAGE_W - MARGIN_X, w.y(top))
        w.page.write_area = [MARGIN_X, round(area_top, 2), round(PAGE_W - MARGIN_X, 2), round(top, 2)]


def render(sections, stamp=None):
    """PDF bytes and the layout: one dict per page with its section, boxes and write area."""
    w = Writer(stamp or time.strftime("%Y-%m-%d %H:%M"))
    for sec in sections:
        draw_section(w, sec)
    pdf = w.finish()
    layout = [{"section": p.section, "boxes": p.boxes, "write_area": p.write_area,
               "size": [round(PAGE_W, 2), round(PAGE_H, 2)], "row": ROW} for p in w.pages]
    return pdf, layout
