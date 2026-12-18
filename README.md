<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/branding/rmpaprika-banner-dark.svg">
    <img src="docs/branding/rmpaprika-banner-light.svg" alt="rMPaprika: your Paprika groceries and pantry on reMarkable" width="100%">
  </picture>
</p>

<p align="center">
  <a href="https://github.com/MaymiPR/rMPaprika/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/MaymiPR/rMPaprika?color=C2301C&label=release"></a>
  <a href="https://github.com/MaymiPR/rMPaprika/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/MaymiPR/rMPaprika/actions/workflows/ci.yml/badge.svg"></a>
  <a href="https://github.com/MaymiPR/rmfakecloud-rs"><img alt="Server: rmfakecloud-rs" src="https://img.shields.io/badge/server-rmfakecloud--rs-4a1710"></a>
  <img alt="reMarkable software: 3.29" src="https://img.shields.io/badge/reMarkable%20software-3.29-4a1710">
  <img alt="Tested on: Paper Pro Move" src="https://img.shields.io/badge/tested%20on-Paper%20Pro%20Move-4a1710">
  <a href="LICENSE"><img alt="License: AGPL v3" src="https://img.shields.io/badge/license-AGPL--3.0-C2301C"></a>
  <a href="https://claude.com/claude-code"><img alt="Built with Claude Code" src="https://img.shields.io/badge/built%20with-Claude%20Code-D97757?logo=claude&logoColor=white"></a>
</p>

# rMPaprika

Puts the pantry and the grocery lists of Paprika 4 on a reMarkable, through [rmfakecloud-rs](https://github.com/MaymiPR/rmfakecloud-rs),
a server you run yourself. Tick items, move them between pantry and groceries, add new ones to a grocery list or the pantry, and see changes from
your phone arrive by themselves.

**Tested on the reMarkable Paper Pro Move only.** rMPaprika has not been run on any other model.

<p align="center">
  <img src="docs/screenshots/hero.png" alt="The pantry in the rMPaprika app on the reMarkable" width="60%">
</p>

| Part | What it is |
|---|---|
| **[rMPaprika](remarkable/rmpaprika)** (this repository) | The app, for [AppLoad](https://github.com/asivery/rm-appload): one QML file, no compiled program. It holds no data and no rules, and talks only to the server |
| **[rmfakecloud-rs](https://github.com/MaymiPR/rmfakecloud-rs)** | The server: a self-hosted cloud for the reMarkable whose Paprika integration holds the Paprika login and offers the lists to the app |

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
- **Add to a grocery list or the pantry.** The box above the list takes one item after another, each filed under
  its aisle.
- **Recipes to cook from.** The recipe library with its views, categories, search and sort, and each recipe with
  its ingredients and directions. Cross off ingredients and highlight the step you are on. The recipes are read
  only.
- **Changes arrive by themselves.** An edit on your phone shows on the reMarkable without a tap, and the other way
  round.
- **Gentle on Paprika.** The server asks Paprika often only while the app is open, and slows down when Paprika asks
  it to.
- **Your login stays on your server.** The reMarkable holds only the address of your server and a token for it.

## Quick start

rMPaprika needs a reMarkable in developer mode with [xovi](https://github.com/asivery/rm-xovi-extensions) and
[AppLoad](https://github.com/asivery/rm-appload), a Paprika account with cloud sync, and a running
[rmfakecloud-rs](https://github.com/MaymiPR/rmfakecloud-rs).
[docs/INSTALL.md](docs/INSTALL.md) has every step with its check; in short:

1. **Server.** In the web app of rmfakecloud-rs: **Integrations**, **Add integration**, **Paprika**, with the login of
   the Paprika account.
2. **Files.** Its Paprika page offers the app's zip, `rmpaprika-<version>-remarkable.zip` (also on the
   [latest release](https://github.com/MaymiPR/rMPaprika/releases/latest)), and the app's settings file `config.qml`
   with the server's address and a token.
3. **reMarkable.** With the tablet linked to the server (**Devices**, **Link**), **Install** beside **rMPaprika app**
   on the page's **The app on the reMarkable** does it with one button. Otherwise the page's commands put the
   `rmpaprika` folder into `/home/root/xovi/exthome/appload/` and `config.qml` into `/home/root/.config/rmpaprika/`.

Each release lists SHA-256 checksums in `SHA256SUMS.txt`, and its files carry GitHub build provenance attestations
(`gh attestation verify <file> --repo MaymiPR/rMPaprika`), so a download can be checked.

## Usage

- **Open the app** from AppLoad's list on the reMarkable, or on reMarkable software 3.29.1 from the entry
  **Paprika** in the reMarkable's sidebar ([docs/INSTALL.md](docs/INSTALL.md)). The pantry and each grocery list are a
  tab.
- **Tick** an item with a tap. A ticked grocery is bought; a ticked pantry item is out of stock.
- **Move** with the row at the top of a list: out-of-stock items to the groceries, bought items to the pantry. **Remove**
  beside it deletes the ticked items instead.
- **Add** with the **+ Add item** box above the pantry or a grocery list: type the item and tap **Add to ...**. The
  box stays open for the next item; **Done** closes it.
- **Hold** an item to rename it, change its quantity or delete it.
- **Recipes** is the first tab. The menu button opens the views, the categories and the sort; the box beside the
  view's name searches. Tap a recipe to open it, then **Ingredients** or **Directions**. A tap crosses an ingredient
  off or highlights a step, and the reMarkable keeps it for the next time.
- **Favorite**, **Pin** and **Edit** under a recipe's name:
  - Edit changes the rating, the times, the notes and the categories;
  - holding an ingredient line or a step changes or removes it;
  - each change is saved to Paprika at once;
  - pinned recipes have their own view in the side menu.
- **Add to groceries** beside it: the recipe's lines by aisle, with what the pantry has in stock or the list has
  already unticked, onto the list you choose from a drop-down, or onto a new list named after the recipe. The lines
  go on as scaled and converted.
- **Scale & Convert** above the ingredients: ¼ to 4 times, or a typed scale such as 1.5 or 50%, and the units as
  written, US or metric. The server does the arithmetic; the recipe in Paprika stays as it is.
- **Cook** with **Start cooking** above the directions: one step at a time, with **Previous** and **Next** and what
  the step uses. A time in a step ("12 minutes") is underlined; tap it to start a timer. Timers show at the bottom;
  tap them to pause or remove one. When one ends, the screen turns black and white three times and shows a card
  until **OK**. The reMarkable has no sound.
- **Settings** (the gear): ticked items last, and scrolling instead of pages.

| Ticking and moving | Settings |
|---|---|
| <img src="docs/screenshots/remarkable-groceries.png" alt="A grocery list with three items ticked and the row that moves them to the pantry" width="260"> | <img src="docs/screenshots/remarkable-settings.png" alt="The settings screen: ticked items stay in place or go to the bottom, long lists as pages or scrolling" width="260"> |

## Compatibility

A combination is listed once it has run on a device. The Paper Pro Move is the only model it has run on; on another model, expect to find out
yourself what works.

| reMarkable | reMarkable software | AppLoad through | Server | Paprika |
|---|---|---|---|---|
| reMarkable Paper Pro Move | 3.29.1.0 | xovi | rmfakecloud-rs on a Raspberry Pi 5 (arm64) | Paprika 4 |

## Building from source

Qt 6's `rcc` packs the app. The command, and the API the app speaks, are in the [build guide](docs/BUILDING.md).

## Contributing

Found a bug? Open an [issue](https://github.com/MaymiPR/rMPaprika/issues/new/choose) with the part, its version and
the reMarkable's software version. To change the code, read [CONTRIBUTING.md](CONTRIBUTING.md) for the local check and
the release steps. Changes per version are in [CHANGELOG.md](CHANGELOG.md).

## Security

**What it protects.** The app on the reMarkable holds a token for your server, never the Paprika password. The token
is kept in a file only the tablet's own user can read.

**What it does not.** Every tap writes to your real Paprika account, and Paprika has no undo for it. The server
(rmfakecloud-rs) keeps the Paprika login in its data folder so it can sync: whoever can read that folder has it
([its README](https://github.com/MaymiPR/rmfakecloud-rs#security)). A mod on the reMarkable runs as root and can read
the token.

**What you do.** Install the app from the server's Paprika page or from this project's releases only.

A way to read the token, or to make the app run something from the content of a list, is a security bug. Please
report it privately, as described in [SECURITY.md](SECURITY.md), not in a public issue.

## License

rMPaprika is open source under the [GNU Affero General Public License v3](LICENSE). [`.provenance`](.provenance)
names every file that has an origin outside this repository.

reMarkable and Paprika are names of their owners and are used only to say what the project connects.
