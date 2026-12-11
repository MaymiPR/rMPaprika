# Building rMPaprika from source

How to build each part on your own machine, and the server's API. A release is built the same way by the Build and
release workflow.

## Server

Docker builds the image; nothing else is needed.

```sh
docker build --pull -t rmpaprika:local server
```

It builds on the newest base image and the newest source of rmapi
([`docker build`](https://docs.docker.com/reference/cli/docker/buildx/build/)). To run your build, replace the
`image:` and `pull_policy:` lines in `compose.yml` with:

```yaml
    build:
      context: <path to this repository>/server
      pull: true
    image: localhost/rmpaprika:latest
```

and start it with `docker compose up -d --build`.

## reMarkable

The app is one QML file packed with Qt 6's resource compiler.

```sh
sh remarkable/rmpaprika/build.sh
```

The script runs [`rcc`](https://doc.qt.io/qt-6/rcc.html) with `--binary --no-compress` and writes
`remarkable/rmpaprika/output/rmpaprika/`, the folder AppLoad expects. `RCC=/path/to/rcc` chooses the program; on Debian
and Ubuntu it is `/usr/lib/qt6/libexec/rcc` from `qt6-base-dev-tools`. Without compression the file loads on a
reMarkable whose Qt lacks the newer compression.

`remarkable/gate-test/` is a small test app with four checks: can an AppLoad app on your reMarkable reach the server?

## The API

With `RMPAPRIKA_API_TOKEN` set, the server offers an HTTP API on port 8080 inside its container, meant to sit behind
a reverse proxy. Every request but `/api/health` needs `Authorization: Bearer <token>`.

| Request | What it does |
|---|---|
| `GET /api/health` | `{"ok": true}`, no login |
| `GET /api/state` | The pantry and lists, ready to draw |
| `GET /api/state?version=V&wait=25` | The same, but waits until it differs from version V |
| `POST /api/toggle` `{"section", "uid"}` | Tick or untick an item. Optional `"value"` sets the tick instead of flipping it |
| `POST /api/edit` `{"section", "uid", "name", "quantity"}` | Rename an item, change its quantity, or both |
| `POST /api/delete` `{"section", "uid"}` | Delete one item for good |
| `POST /api/move` `{"from"}` | `"pantry"`: out-of-stock items to the default list. A list uid: purchased items to the pantry |
| `POST /api/remove` `{"from"}` | Delete the ticked items for good. `"pantry"`: the out-of-stock items. A list uid: its purchased items |
| `POST /api/add` `{"list", "name"}` | Add a typed item |
| `POST /api/write` `{"list", "strokes"}` | Read one handwritten line and add it |
| `POST /api/review` `{"list", "id", "accept"}` | Settle a line that could not be read |
| `POST /api/refresh` `{}` | Ask Paprika now |

Changes show in the next `state` at once and are sent to Paprika together a moment later.

## The PDF page

Before the app existed, the server drew the lists as a PDF on the reMarkable and read pen marks from it. That code is
still in the server and is off; `PDF_PAGE=1` switches it on. It then needs rmfakecloud, a paired `rmapi.conf`
mounted at `/config`, `RMAPI_HOST`, and optionally `REMARKABLE_FOLDER`, `DOC_NAME`, `PANTRY_COLUMNS` and `LIST_COLUMNS`.

## The local check

`bash scripts/check.sh` runs the repository checks, the lint tools and the app's build, and prints one `CHECK`
line. `--image` adds the image build. CONTRIBUTING.md says when it is required.
