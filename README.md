<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/branding/rmpaprika-banner-dark.svg">
    <img src="docs/branding/rmpaprika-banner-light.svg" alt="rmPaprika: your Paprika groceries and pantry on reMarkable" width="100%">
  </picture>
</p>

<p align="center">
  <a href="https://github.com/MaymiPR/rmPaprika/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/MaymiPR/rmPaprika?color=C2301C&label=release"></a>
  <a href="https://github.com/MaymiPR/rmPaprika/actions/workflows/ci.yml"><img alt="CI" src="https://github.com/MaymiPR/rmPaprika/actions/workflows/ci.yml/badge.svg"></a>
  <img alt="Tested on: Paper Pro Move, software 3.29.1" src="https://img.shields.io/badge/tested%20on-Paper%20Pro%20Move%2C%203.29.1-4a1710">
  <a href="LICENSE"><img alt="License: AGPL v3" src="https://img.shields.io/badge/license-AGPL--3.0-C2301C"></a>
  <a href="https://claude.com/claude-code"><img alt="Built with Claude Code" src="https://img.shields.io/badge/built%20with-Claude%20Code-D97757?logo=claude&logoColor=white"></a>
</p>

# rmPaprika

Your Paprika 4 pantry and grocery lists on a reMarkable tablet: tick, move and add items on the tablet, and see your
phone's changes arrive by themselves. An app for AppLoad or the reMarkable's own sidebar, served by the Paprika
integration of [rmfakecloud-rs](https://github.com/MaymiPR/rmfakecloud-rs), a server you run yourself.

<p align="center">
  <img src="docs/screenshots/hero.png" width="45%"
    alt="The rmPaprika app on a reMarkable Paper Pro Move: a made-up grocery list of eight items by aisle, with the box to add an item">
</p>

This repository holds the app: one QML file and its icons, with no compiled program. The server part lives in
rmfakecloud-rs, which keeps the Paprika login, talks to Paprika and offers the lists to the app. The app holds no
data and no rules of its own.

> **Tested on a reMarkable Paper Pro Move, software 3.29.1,** with rmfakecloud-rs on a Raspberry Pi 5 and Paprika 4.
> Not tested: any other model or software version.

rmPaprika is an independent project. It is not affiliated with, endorsed by or sponsored by reMarkable AS or Hindsight
Labs, the makers of Paprika; their names only say what it connects. Paprika has no official API: the server uses the
sync addresses of the Paprika apps, so it can stop working when Paprika changes them. Changing a reMarkable this way
is at your own risk.

## Features

- **Pantry and grocery lists**, one tab each, by aisle in Paprika's order.
- **Tick, move, remove.** A ticked grocery is bought, a ticked pantry item is out of stock; one tap moves them to the
  other side, two taps delete them.
- **Add items** to the pantry or a grocery list from a box above it, one after another, each under its aisle.
- **Recipes to cook from.** The library with its views, categories, search and sort; each recipe with its
  ingredients and directions. Cross off ingredients and highlight the step you are on.
- **Scale, groceries and small edits.** Scale and convert a recipe, put its lines on a grocery list, and change
  its rating, times, notes, categories, favourite or pin from the tablet.
- **Cook mode and timers.** One step at a time with what it uses; a time in a step starts a timer, and the screen
  flashes when it ends. While a timer runs, the screen stays on with the Keep awake mod
  ([rmKeepAwake](https://github.com/MaymiPR/rmKeepAwake)), a setting that is on by default.
- **Live.** A change on your phone shows on the reMarkable without a tap, and the other way round.
- **Your login stays on your server.** The tablet holds your server's address and a token, never the Paprika
  password. The server asks Paprika often only while the app is open, and backs off when Paprika asks it to.

| Ticking and moving | Settings |
|---|---|
| <img src="docs/screenshots/placeholder.svg" width="260" alt="Placeholder, not a screenshot yet: a grocery list with items ticked and the row that moves them to the pantry"> | <img src="docs/screenshots/remarkable-settings.png" width="260" alt="The settings screen: ticked grocery items stay in place or go to the bottom; long lists as pages or scrolling"> |

## Quick start

You need a reMarkable in developer mode with [xovi](https://github.com/asivery/rm-xovi-extensions) and
[AppLoad](https://github.com/asivery/rm-appload), a Paprika 4 account with cloud sync, and a running
[rmfakecloud-rs](https://github.com/MaymiPR/rmfakecloud-rs).

1. In the rmfakecloud-rs web app: **Integrations**, **Add integration**, **Paprika**, with your Paprika login.
2. On its Paprika page, under **The app on the reMarkable**: with the tablet linked (**Devices**, **Link**), choose
   **Install** beside **rmPaprika app**. Without the link, download the app's zip and `config.qml` there and copy
   them as the page shows.
3. On the reMarkable, open **rmPaprika** in AppLoad, or on software 3.29.1 install the sidebar entry instead and
   open **Paprika** in the sidebar. Keep one of the two, never both.

[docs/INSTALL.md](docs/INSTALL.md) has every step with its check, the copy commands, the sidebar entry and updating.
Each release lists checksums in `SHA256SUMS.txt` and carries build attestations
(`gh attestation verify <file> --repo MaymiPR/rmPaprika`).

## Usage

- **Open** the app from AppLoad, or on software 3.29.1 from **Paprika** in the reMarkable's sidebar
  ([the sidebar entry](docs/INSTALL.md#the-sidebar-entry-instead-of-appload)).
- **Tap** an item to tick it. The row at the top of a list moves the ticked items; **Remove** beside it deletes them
  after a second tap.
- **+ Add item** above a list: type, tap **Add to ...**, and go on with the next; **Done** closes the box.
- **Hold** an item to rename it, change its quantity or delete it.
- **Recipes** is the first tab: the menu button opens the views, categories and sort, the box beside the view's
  name searches. Open a recipe, then **Ingredients** or **Directions**; a tap crosses an ingredient off or
  highlights a step.
- **Favorite**, **Pin** and **Edit** under a recipe's name. Edit changes the rating, the times, the notes and the
  categories; holding an ingredient line or a step changes or removes it. Each change is saved to Paprika at once.
- **Add to groceries** beside them: the recipe's lines by aisle, with what the pantry has in stock or the list has
  already unticked, onto the list you choose from a drop-down or a new list named after the recipe, as scaled and
  converted.
- **Scale & Convert** above the ingredients: ¼ to 4 times or a typed scale, and the units as written, US or metric.
  The recipe in Paprika stays as it is.
- **Start cooking** above the directions shows one step at a time with **Previous** and **Next**; with a step
  highlighted, **Start at step N** beside it starts there and **Edit step** opens that step, and a tap on a step while
  cooking goes to it. Tap an underlined time to start a timer; timers show at the bottom, tap one to pause or remove it.
- **The gear** opens the settings: ticked items to the bottom, scrolling instead of pages, and keeping the screen on
  while a timer runs (with the Keep awake mod).

## Configuration

The app reads `/home/root/.config/rmpaprika/config.qml`, which the server's Paprika page writes for you:

| Setting | Holds |
|---|---|
| `url` | Your rmfakecloud-rs address followed by `/paprika` |
| `token` | The token the Paprika page made for the app; a new one ends the old one |
| `tickedLast`, `scrolling`, `awakeTimers` | Starting values for the three settings; a choice made in the app wins |

How often the server asks Paprika, and an address to call after each good check, are set on the server's Paprika
page ([its guide](https://github.com/MaymiPR/rmfakecloud-rs/blob/main/docs/usage/paprika.md)).

## Documentation

| Document | For |
|---|---|
| [docs/INSTALL.md](docs/INSTALL.md) | Every install step with its check, the sidebar entry, updating, when a check fails |
| [docs/BUILDING.md](docs/BUILDING.md) | Building the app with Qt 6's `rcc`, and the API it speaks |
| [CHANGELOG.md](CHANGELOG.md) | Changes per version |
| [SECURITY.md](SECURITY.md) | What the app protects, and how to report a weakness |

## How it was built

The app and this documentation are made with Claude (Anthropic's AI). Every release runs on the maintainer's own
reMarkable before it is published.

## Contributing

Found a bug? Open an [issue](https://github.com/MaymiPR/rmPaprika/issues/new/choose) with the app's version (on its
settings screen), your reMarkable's software version and the server's version. To change the code, read
[CONTRIBUTING.md](CONTRIBUTING.md).

## Security

The tablet holds a token for your server in a file only its own user can read; the server keeps the Paprika login
([its README](https://github.com/MaymiPR/rmfakecloud-rs#security)). Every change in the app writes to your real
Paprika account, and Paprika has no undo. A way to read the token, or to make the app run something from a list's
content, is a security bug: report it privately as [SECURITY.md](SECURITY.md) describes, not in a public issue.

## License

rmPaprika is free software under the [GNU Affero General Public License v3](LICENSE).
[`.provenance`](.provenance) names every file that comes from outside this repository.
