# Changelog

User-facing changes per version, newest first. `## Unreleased` collects the next release; `scripts/bump_version.py`
adds `## x.y.z (date)` under it, and `scripts/release_notes.py` publishes that section as the release notes. Under
each version: `### Highlights` (prose, optional), then `### New`, `### Improved`, `### Fixed`, `### Known issues`,
each only when it has content, with bullets `- **Topic:** what changed, naming the part`.

## Unreleased

### Highlights

The first public release: the app on the reMarkable. Its server is the Paprika integration of
[rmfakecloud-rs](https://github.com/MaymiPR/rmfakecloud-rs), set up in that server's web app.

### New

- **Awake while timing:** while a timer runs, the screen stays on until a minute after the last running timer ends,
  with the Keep awake mod on the tablet ([rmKeepAwake](https://github.com/MaymiPR/rmKeepAwake)); a small "SCREEN ON"
  mark before the timers says so. It is a setting, on by default, and works without the server.
- **Recipe page bottom:** the page turner sits flush with the bottom in one place, with the running timers as one plain
  line beside it, so more of the steps fit; the hint under the steps is gone. Elsewhere the timers keep a slim row of
  their own at the bottom, so nothing above it moves when a timer starts or ends.
- **Lists on the reMarkable:** the pantry and the grocery lists by aisle, with ticking, moving between pantry and
  groceries, renaming, quantities and deleting.
- **Adding items:** a box above the pantry and above every grocery list takes one typed item after another.
- **Live updates:** a change made in a Paprika app shows on the reMarkable by itself.
- **The app's version:** the settings screen names it.
- **Sidebar entry:** on reMarkable software 3.29.1 the app can open from an entry **Paprika** in the reMarkable's
  sidebar, without AppLoad (`rmpaprika-<version>-sidebar.zip`, [docs/INSTALL.md](docs/INSTALL.md)). The AppLoad
  build stays.
- **The logo** stands left of the app's name at the top of the lists, as tall as the header.
- **Recipes, read only:** a Recipes tab with the library (All Recipes, Most Recent, Top Rated, Favorites,
  Uncategorized and the categories, a search and a sort) and each recipe with its photo, times, Ingredients and
  Directions. A tap crosses an ingredient off or highlights a step. Needs rmfakecloud-rs with recipes.
- **Small edits, favourite and pin:** a recipe's rating, times, notes, categories, one ingredient line or step,
  favourite and pin are changed from the tablet and saved to Paprika; Pinned is a view in the side menu.
- **Add to groceries:** a recipe's lines go onto a grocery list by aisle; those the pantry has in stock or the list
  has already start unticked. The list is chosen from a drop-down, or is a new one named after the recipe.
- **Scale & Convert:** a sheet above the ingredients scales a recipe (quick choices or a typed scale) and shows it
  as written, in US or in metric units, without changing it in Paprika.
- **Cook mode and timers:** **Start cooking** shows one step at a time with what it uses. Times in the directions
  start timers, kept by the server, shown at the bottom and announced by a flashing card when they end. Timers run
  while the app is open; one that ended meanwhile is shown when it opens.

### Improved

- **One server:** the app's server is rmfakecloud-rs, whose Paprika page connects the Paprika account, makes the
  app's `config.qml` and offers the app. The project's own server (the image `ghcr.io/maymipr/rmpaprika`, a release
  candidate only) is retired and gets no further versions: connect Paprika in rmfakecloud-rs, put its `config.qml`
  on the reMarkable, then stop the old container ([docs/INSTALL.md](docs/INSTALL.md)).
- **No pen:** adding an item by pen is removed; items are typed.
- **Release tags:** a release is tagged `v` and its version (`v1.0.0`); the files in it keep the bare version
  (`rmpaprika-1.0.0-remarkable.zip`). The candidate `1.0.0-rc.1` keeps its tag.

### Known issues

- **No official API:** the server uses the sync addresses of the Paprika apps and can stop working when Paprika
  changes them.
