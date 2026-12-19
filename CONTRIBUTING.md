# Contributing to rmPaprika

How to build, test, change and release. [STANDARDS.md](STANDARDS.md) is the reference for every rule named here;
[CLAUDE.md](CLAUDE.md) is the short form for a session.

## The one rule

The app holds no data and no rules: it draws what the server sends and sends every tap back. A rule about the
lists belongs to the server, the Paprika integration of
[rmfakecloud-rs](https://github.com/MaymiPR/rmfakecloud-rs) (`src/paprika/` there), and is changed there.

## Build

Qt 6's `rcc` packs the app. The command is in [docs/BUILDING.md](docs/BUILDING.md).

## Tests

The app is tried on a reMarkable against a running rmfakecloud-rs; `remarkable/gate-test/` checks first that an
AppLoad app can reach it. The server's rules have their tests in rmfakecloud-rs.

## The local check

```sh
bash scripts/check.sh
```

It prints one `CHECK` line and exits 0 only when no step failed and none is incomplete. It is the proof of a change
before CI runs the same steps on the pull request. It installs nothing: markdownlint-cli2 0.24.1, yamllint
1.38.0, actionlint 1.7.12, shellcheck and Qt 6's `rcc` are installed by hand once.

## Changing the code

1. Branch `fix/<slug>`, `feature/<slug>` or `chore/<slug>` from main.
2. Make the change.
3. `bash scripts/check.sh` passes.
4. A change to what a user sees runs on a device: say in the pull request which reMarkable software and what was done.
5. Squash merge; add the CHANGELOG line under `## Unreleased`.

## Security fixes

A fix for a reported weakness follows the project's
[security fix flow](https://github.com/MaymiPR/rmfakecloud-rs/blob/main/CONTRIBUTING.md#security-fixes):
a draft advisory, neutral branch and pull request titles, the release, then the advisory. Never describe an unfixed
weakness in a public issue, pull request, commit message or CHANGELOG entry.

## Making a release

The flow is in STANDARDS.md under "Release flow"; `.github/RELEASE_CHECKLIST.md` is the list to tick, opened as an
issue: `gh issue create --title "Release x.y.z checklist" --body-file .github/RELEASE_CHECKLIST.md`. In short: the
local check, a run of the app on a device, `python scripts/bump_version.py x.y.z`, push main, and on approval
`bump_version.py x.y.z --tag` and the push of the tag `vx.y.z`.

## Repository layout

| Path | Holds |
|---|---|
| `remarkable/rmpaprika/` | the app: `ui/rmpaprika.qml`, its icons, `manifest.json` for AppLoad, `build.sh`, `config.example.qml` |
| `remarkable/gate-test/` | a test app: can an AppLoad app reach the server |
| `docs/`, `scripts/`, `.github/` | as STANDARDS.md describes |

## Versions

One version, written by `scripts/bump_version.py` into `appVersion` in `remarkable/rmpaprika/ui/rmpaprika.qml`; the
app's settings screen shows it. The app's `manifest.json` holds no version: AppLoad reads none. The release tag is
`v` and the version (`v1.2.0`); the version in the files and in the release's file names stays bare.

## Frozen identity

| Item | Value |
|---|---|
| App id on the reMarkable | `rmpaprika`, in `/home/root/xovi/exthome/appload/rmpaprika/` |
| reMarkable settings file | `/home/root/.config/rmpaprika/config.qml` with `url`, `token`, `tickedLast`, `scrolling` |
| API | the paths and JSON keys of docs/BUILDING.md, as rmfakecloud-rs serves them under `/paprika` |

## Deviations from the standard

- The repository has no server part, no `server/` and `deploy/`, no image and no `VERSIONS.txt`: the server of the
  app is the Paprika integration of rmfakecloud-rs, which replaced the project's own server (the image
  `ghcr.io/maymipr/rmpaprika`, last built for 1.0.0-rc.1).
- CI has no test job: the app has no rules of its own to test, and is tried on a device.
- The app in `remarkable/` is QML, not Rust, because AppLoad runs QML apps.
- The scripts in `scripts/` are Python, not Rust, so this repository needs no Rust toolchain.
- The app has a debug-only screenshot option (`debugShots` in `config.qml`, off by default) that saves each screen it
  opens through the rm-shot xovi extension, so that a screen can be checked on the device without a camera.
