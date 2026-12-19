# CLAUDE.md: instructions for working in rmPaprika

rmPaprika puts the pantry and grocery lists of Paprika 4 on a reMarkable (AGPL-3.0). This repository is the
reMarkable part: an AppLoad app, one QML file. Its server is the Paprika integration of rmfakecloud-rs
(`MaymiPR/rmfakecloud-rs`, `src/paprika/`); a rule about the lists is changed there. Read this page first, then
[CONTRIBUTING.md](CONTRIBUTING.md) (how to build, test, change and release) and [STANDARDS.md](STANDARDS.md) (the
rules in full; the deviations are in CONTRIBUTING.md).

## The check

One command proves a change locally, before CI runs the same checks on the pull request:

```text
bash scripts/check.sh
```

It runs the repository checks and the lint tools and builds the app, prints one
`CHECK` line and exits 0 only when no step failed and none is incomplete. Run it before every commit that is handed
over, every push and every pull request. It never installs a tool and never downloads a dependency.

## Where things are

| Path | Holds |
|---|---|
| `remarkable/rmpaprika/` | the app's QML, icons and `build.sh`; `output/` is built and never tracked |
| `remarkable/gate-test/` | a test app: can an AppLoad app reach the server |
| `docs/` | `INSTALL.md`, `BUILDING.md` (the app's build and the API it speaks), branding, screenshots |
| `scripts/` | the check, the version and the release-notes scripts |

## Rules for a change

- Work on `feature/<slug>`, `fix/<slug>`, `chore/<slug>` or `release/x.y.z`; `main` is the only long-lived branch. A
  branch is squash-merged and deleted on both sides at merge.
- A commit has one imperative subject line of at most 72 characters and an optional body with what and why; no
  quotations, attributions, absolute paths or session names. Commits carry the no-reply identity that
  `scripts/bump_version.py` states.
- A change to what a user sees runs on a device before it is merged.
- The app holds no data and no rules: it draws what the server sends and sends every tap back. A change to what
  happens to an item is made in rmfakecloud-rs, with its test there.
- The app speaks the API of docs/BUILDING.md. A change to it is made in rmfakecloud-rs first, and the app keeps
  working against the server before that change.
- A new rule says what it does with state written before it existed.
- Messages a user reads say "server", never the machine it runs on.
- The version is `appVersion` in `rmpaprika.qml`, written by `scripts/bump_version.py`, never by hand. Documents follow the style of STANDARDS.md:
  the reference voice, no logs or dated notes, no em or en dashes; every command in a document is checked against
  its program's official documentation and linked.
- The frozen identity in CONTRIBUTING.md never changes once a release has shipped.
- A deviation from STANDARDS.md is one sentence in CONTRIBUTING.md under "Deviations from the standard".

## Never

- Never write a host name, address, tailnet name, device id, account name, e-mail address or token of a real
  installation into a tracked file, a commit message, an issue or a log excerpt. Examples use `example.com`, the
  addresses of RFC 5737 and `CHANGE_ME`.
- Never ask for, print or compare a secret in the clear. A token is compared by its length and a short fingerprint.
- Never commit anything of reMarkable's or Paprika's: a firmware file, a font, an icon, an extracted interface
  file, a response of a real account.
- Never push a tag, publish a release, change the repository's visibility or change a workflow's triggers
  without the owner's approval, given for that action. A change reaches `main` only through a pull request.
- Never install or download a tool or a dependency without the owner's approval, and never silence a warning with a
  global setting.
