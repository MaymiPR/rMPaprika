# Contributing to rMPaprika

How to build, test, change and release. [STANDARDS.md](STANDARDS.md) is the reference for every rule named here;
[CLAUDE.md](CLAUDE.md) is the short form for a session.

## The one rule

The server is a guest on an account it does not own: it asks Paprika as rarely as the user's settings allow, slows
down when Paprika says so, and never changes an item the user did not touch.

## Build

Docker for the server, Qt 6's `rcc` for the app. The commands are in [docs/BUILDING.md](docs/BUILDING.md).

## Tests

`server/tools/paprika_check.py` runs inside the container against the real account and tests the addresses the
server uses. The app is tried on a reMarkable against a running server; `remarkable/gate-test/` checks first that an
AppLoad app can reach it.

## The local check

```sh
bash scripts/check.sh            # every step a tool is present for
bash scripts/check.sh --image    # also the image build
```

It prints one `CHECK` line and exits 0 only when no step failed and none is incomplete. It is the proof of a change
while the repository is private and no workflow runs. It installs nothing: markdownlint-cli2 0.24.1, yamllint
1.38.0, actionlint 1.7.12, shellcheck and Qt 6's `rcc` are installed by hand once.

## Changing the code

1. Branch `fix/<slug>`, `feature/<slug>` or `chore/<slug>` from main.
2. Make the change.
3. `bash scripts/check.sh` passes.
4. A change to what a user sees runs on a device: say in the pull request which reMarkable software and what was done.
5. Squash merge; add the CHANGELOG line under `## Unreleased`.

## Making a release

The flow is in STANDARDS.md under "Release flow"; `.github/RELEASE_CHECKLIST.md` is the list to tick, opened as an
issue: `gh issue create --title "Release x.y.z checklist" --body-file .github/RELEASE_CHECKLIST.md`. In short: the
local check, a run of both parts on a device, `python scripts/bump_version.py x.y.z`, push main, and on approval
`bump_version.py x.y.z --tag` and the push of the tag.

## Repository layout

| Path | Holds |
|---|---|
| `server/` | `rmpaprika_server.py` (the loop and every rule), `paprika.py` (the Paprika account), `api.py` (the API for the app), `myscript.py` (reading handwriting), `common_items.py` (aisles of common items), `pdf_page.py` (the PDF page, off by default), `rmpatch/`, `tools/` |
| `remarkable/rmpaprika/` | the app: `ui/rmpaprika.qml`, its icons, `manifest.json` for AppLoad, `build.sh`, `config.example.qml` |
| `remarkable/gate-test/` | a test app: can an AppLoad app reach the server |
| `deploy/` | the compose file and the env file, as examples |
| `docs/`, `scripts/`, `.github/` | as STANDARDS.md describes |

## Versions

One version for both parts, written by `scripts/bump_version.py` into `server/rmpaprika_server.py`. The app's
`manifest.json` holds no version: AppLoad reads none. The tag is the bare version.

## Frozen identity

| Item | Value |
|---|---|
| Image | `ghcr.io/maymipr/rmpaprika` |
| App id on the reMarkable | `rmpaprika`, in `/home/root/xovi/exthome/appload/rmpaprika/` |
| reMarkable settings file | `/home/root/.config/rmpaprika/config.qml` with `url`, `token`, `tickedLast`, `scrolling` |
| API | the paths and JSON keys of docs/BUILDING.md, the bearer token `RMPAPRIKA_API_TOKEN` |
| Server state | `/state` |
| Service user | 1994 |

## Deviations from the standard

- `server/tests/` does not exist: the server's rules depend on answers of the Paprika account, and no pretend
  account has been written. CI compiles the server's modules inside the image instead of running tests.
- The server reads `KITCHEN_API_TOKEN` when `RMPAPRIKA_API_TOKEN` is not set: the setting's name from before the
  project had its name.
