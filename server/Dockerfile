# syntax=docker/dockerfile:1
# rMPaprika Server: Paprika 4 pantry and groceries as pages on the reMarkable.

# 1. rmapi (ddvk fork), the client that talks to rmfakecloud, built from its latest source,
#    the same way as in rMObsidian Server, plus rmpatch, a small tool built on rmapi's own
#    sync code that replaces files inside the existing document (so a redraw updates the
#    one PDF instead of making a new one)
FROM golang:alpine AS rmapi
ADD https://github.com/ddvk/rmapi.git#master /src
COPY rmpatch/main.go /src/cmd/rmpatch/main.go
WORKDIR /src
RUN CGO_ENABLED=0 go build -ldflags="-s -w" -o /out/rmapi . \
 && CGO_ENABLED=0 go build -ldflags="-s -w" -o /out/rmpatch ./cmd/rmpatch

# 2. The server
FROM python:3-slim
# reportlab draws the pages (docs.reportlab.com); rmscene reads the reMarkable's pages to
# see whether anything is written on them; fonttools makes the font files below
RUN pip install --no-cache-dir --root-user-action=ignore reportlab rmscene fonttools
# Noto Sans, the reMarkable's own typed-text font (SIL Open Font License), from Google Fonts.
# Google ships one variable font; reportlab needs fixed weights, so make Regular and Bold.
RUN python - <<'PY'
import pathlib, urllib.request
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
out = pathlib.Path("/app/fonts"); out.mkdir(parents=True, exist_ok=True)
base = "https://github.com/google/fonts/raw/main/ofl/notosans/"
urllib.request.urlretrieve(base + "NotoSans%5Bwdth,wght%5D.ttf", "/tmp/NotoSans.ttf")
urllib.request.urlretrieve(base + "OFL.txt", out / "OFL.txt")
for weight, name in ((400, "Regular"), (700, "Bold")):
    font = instancer.instantiateVariableFont(TTFont("/tmp/NotoSans.ttf"), {"wght": weight, "wdth": 100})
    font.save(out / f"NotoSans-{name}.ttf")
PY
COPY --from=rmapi /out/rmapi /out/rmpatch /usr/local/bin/
COPY rmpaprika_server.py pdf_page.py paprika.py myscript.py common_items.py api.py /app/
COPY tools/paprika_check.py /app/tools/
RUN groupadd -g 1994 rmpaprika && useradd -u 1994 -g 1994 -M -d /config rmpaprika
USER 1994:1994
ENV HOME=/config \
    RMAPI_CONFIG=/config/rmapi.conf \
    PYTHONUNBUFFERED=1
WORKDIR /app
ENTRYPOINT ["python", "/app/rmpaprika_server.py"]
