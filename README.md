<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/branding/rmpaprika-banner-dark.svg">
    <img src="docs/branding/rmpaprika-banner-light.svg" alt="rMPaprika: your Paprika groceries and pantry on reMarkable" width="100%">
  </picture>
</p>

<p align="center">
  <a href="https://github.com/MaymiPR/rMPaprika/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/MaymiPR/rMPaprika?color=C2301C&label=release"></a>
  <a href="https://github.com/MaymiPR/rMPaprika/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/MaymiPR/rMPaprika/actions/workflows/ci.yml/badge.svg"></a>
  <img alt="Parts: Server, reMarkable" src="https://img.shields.io/badge/parts-Server%20%7C%20reMarkable-4a1710">
  <img alt="reMarkable software: 3.29" src="https://img.shields.io/badge/reMarkable%20software-3.29-4a1710">
  <img alt="Tested on: Paper Pro Move" src="https://img.shields.io/badge/tested%20on-Paper%20Pro%20Move-4a1710">
  <a href="LICENSE"><img alt="License: AGPL v3" src="https://img.shields.io/badge/license-AGPL--3.0-C2301C"></a>
  <a href="https://claude.com/claude-code"><img alt="Built with Claude Code" src="https://img.shields.io/badge/built%20with-Claude%20Code-D97757?logo=claude&logoColor=white"></a>
</p>

# rMPaprika

Puts the pantry and the grocery lists of Paprika 4 on a reMarkable, through a server you run yourself. Tick
items, move them between pantry and groceries, add new ones by keyboard or pen, and see changes from your phone
arrive by themselves.

**Tested on the reMarkable Paper Pro Move only.** rMPaprika has not been run on any other model.

<p align="center">
  <img src="docs/screenshots/hero.png" alt="The pantry in the rMPaprika app on the reMarkable" width="60%">
</p>

| Part | What it is |
|---|---|
| **[rMPaprika Server](server)** | A small Docker image that holds the Paprika login and offers the lists through an API. Runs on any machine that is always on and that the reMarkable can reach |
| **[rMPaprika reMarkable](remarkable/rmpaprika)** | The app, for [AppLoad](https://github.com/asivery/rm-appload): one QML file, no compiled program. It talks only to rMPaprika Server |

> rMPaprika is an independent project. It is not affiliated with, endorsed by or sponsored by reMarkable AS or by
> Hindsight Labs, the makers of Paprika. Their names are theirs and only say what the project connects. Paprika has
> no official API: the server uses the sync addresses the Paprika apps use, as the community has documented them, so
> it can stop working when Paprika changes them. Changing a reMarkable this way is at your own risk.

## How it was built

rMPaprika is made with Claude (Anthropic's AI): the code and this documentation. Every release runs on the
maintainer's own devices before it is published; the [compatibility table](#compatibility) lists them.

## Features

- **Pantry and grocery lists on the reMarkable**, by aisle, in the order Paprika shows them.
- **Tick, move, remove.** Tick a grocery as bought or a pantry item as out of stock; move the out-of-stock items to
  the groceries, or the bought ones to the pantry, with one tap.
- **Add by keyboard or by pen.** A handwritten line is read with MyScript when you supply its keys; a line that
  cannot be read is kept for you to settle.
- **Changes arrive by themselves.** An edit on your phone shows on the reMarkable without a tap, and the other way
  round.
- **Gentle on Paprika.** The server asks Paprika often only while the app is open, and slows down when Paprika asks
  it to.
- **Your login stays on your server.** The reMarkable holds only the address of your server and a token for it.

## Quick start

rMPaprika needs a reMarkable in developer mode with [xovi](https://github.com/asivery/rm-xovi-extensions) and
[AppLoad](https://github.com/asivery/rm-appload), and a Paprika account with cloud sync.
[docs/INSTALL.md](docs/INSTALL.md) has every step with its check; in short:

1. **Server.** Copy [`deploy/compose.example.yml`](deploy/compose.example.yml) and
   [`deploy/env.example`](deploy/env.example) to the machine that runs it, fill in the Paprika login and a token,
   and start it: `docker compose up -d`. The image is `ghcr.io/maymipr/rmpaprika`.
2. **An address.** Put an HTTPS address the reMarkable can reach in front of the server's port 8080.
3. **reMarkable.** Download `rmpaprika-<version>-remarkable.zip` from the
   [latest release](https://github.com/MaymiPR/rMPaprika/releases/latest), put its `rmpaprika` folder into
   `/home/root/xovi/exthome/appload/` on the reMarkable, and write the address and the token into the app's settings
   file.

Each release lists SHA-256 checksums in `SHA256SUMS.txt`, and its files carry GitHub build provenance attestations
(`gh attestation verify <file> --repo MaymiPR/rMPaprika`), so a download can be checked.

## Usage

- **Open the app** from AppLoad's list on the reMarkable. The pantry and each grocery list are a tab.
- **Tick** an item with a tap. A ticked grocery is bought; a ticked pantry item is out of stock.
- **Move** with the row at the top of a list: out-of-stock items to the groceries, bought items to the pantry. **Remove**
  beside it deletes the ticked items instead.
- **Add** with **+ Add item** at the bottom of a grocery list: type on the keys, or write one item with the pen.
- **Hold** an item to rename it, change its quantity or delete it.
- **Settings** (the gear): ticked items last, and scrolling instead of pages.

| Ticking and moving | Adding by pen | Settings |
|---|---|---|
| <img src="docs/screenshots/remarkable-groceries.png" alt="A grocery list with three items ticked and the row that moves them to the pantry" width="260"> | <img src="docs/screenshots/remarkable-add.png" alt="An item written by pen on the line at the bottom of a grocery list" width="260"> | <img src="docs/screenshots/remarkable-settings.png" alt="The settings screen: ticked items stay in place or go to the bottom, long lists as pages or scrolling" width="260"> |

## Compatibility

A combination is listed once it has run on a device. The Paper Pro Move is the only model it has run on; on another model, expect to find out
yourself what works.

| reMarkable | reMarkable software | AppLoad through | Server on | Paprika |
|---|---|---|---|---|
| reMarkable Paper Pro Move | 3.29.1.0 | xovi | Raspberry Pi 5 (arm64), Docker | Paprika 4 |

## Building from source

Docker for the server; Qt 6's `rcc` for the app. The commands, and the server's API, are in the
[build guide](docs/BUILDING.md).

## Contributing

Found a bug? Open an [issue](https://github.com/MaymiPR/rMPaprika/issues/new/choose) with the part, its version and
the reMarkable's software version. To change the code, read [CONTRIBUTING.md](CONTRIBUTING.md) for the local check and
the release steps. Changes per version are in [CHANGELOG.md](CHANGELOG.md).

## Security

The server holds your Paprika login. A way to read it, or to reach the API without the token, is a security bug.
Please report it privately, as described in [SECURITY.md](SECURITY.md), not in a public issue.

## License

rMPaprika is open source under the [GNU Affero General Public License v3](LICENSE). The server's image builds
[rmapi](https://github.com/ddvk/rmapi) (AGPL-3.0) and uses [ReportLab](https://www.reportlab.com/opensource/)
(BSD-3-Clause), [rmscene](https://github.com/ricklupton/rmscene) (MIT) and the Noto Sans font (SIL Open Font
License 1.1). [`.provenance`](.provenance) names every file that has an origin outside this repository.

reMarkable and Paprika are names of their owners and are used only to say what the project connects.
