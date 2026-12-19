# Building rmPaprika from source

How to build the app on your own machine, and the API it speaks. A release is built the same way by the Build and
release workflow.

## The app

The app is one QML file packed with Qt 6's resource compiler.

```sh
sh remarkable/rmpaprika/build.sh
```

The script runs [`rcc`](https://doc.qt.io/qt-6/rcc.html) with `--binary --no-compress` and writes
`remarkable/rmpaprika/output/rmpaprika/`, the folder AppLoad expects. `RCC=/path/to/rcc` chooses the program; on Debian
and Ubuntu it is `/usr/lib/qt6/libexec/rcc` from `qt6-base-dev-tools`. Without compression the file loads on a
reMarkable whose Qt lacks the newer compression.

The same script writes `remarkable/rmpaprika/output/sidebar/`: `rmpaprika/rmpaprika.qml`, the app as one text file with
its pictures held in it as data addresses, and [`rmpaprika-sidebar-3.29.qmd`](../remarkable/rmpaprika-sidebar-3.29.qmd),
the qt-resource-rebuilder patch that adds the sidebar entry. The sidebar draws only its own icons, so the patch holds
the logo ([`docs/branding/rmpaprika-mark.svg`](branding/rmpaprika-mark.svg), cropped to the drawing) and sets it into
the entry's icon once it has loaded, 64 high and centred on the stock icons' 48 box. The patch loads the app with a
`Loader` only while it is open and calls the app's `unloading()` before it lets it go, the same contract AppLoad uses.

`remarkable/gate-test/` is a small test app with four checks: can an AppLoad app on your reMarkable reach the server?

## The API

The server is the Paprika integration of [rmfakecloud-rs](https://github.com/MaymiPR/rmfakecloud-rs) (`src/paprika/` there). It answers under the app's
`url`, its own address followed by `/paprika`. Every request but `/api/health` needs `Authorization: Bearer <token>`,
the token its Paprika page made for the app.

| Request | What it does |
|---|---|
| `GET /api/health` | `{"ok": true}`, no login |
| `GET /api/state` | The pantry and lists, ready to draw. A section with `"write_in": true` takes new items |
| `GET /api/state?version=V&wait=25` | The same, but waits until it differs from version V |
| `POST /api/toggle` `{"section", "uid"}` | Tick or untick an item. Optional `"value"` sets the tick instead of flipping it |
| `POST /api/edit` `{"section", "uid", "name", "quantity"}` | Rename an item, change its quantity, or both |
| `POST /api/delete` `{"section", "uid"}` | Delete one item for good |
| `POST /api/move` `{"from"}` | `"pantry"`: out-of-stock items to the default list. A list uid: purchased items to the pantry |
| `POST /api/remove` `{"from"}` | Delete the ticked items for good. `"pantry"`: the out-of-stock items. A list uid: its purchased items |
| `POST /api/add` `{"list", "name"}` | Add a typed item to a list (its uid) or to the pantry (`"pantry"`) |
| `POST /api/refresh` `{}` | Ask Paprika now |
| `GET /api/recipes?view=V&sort=S&q=Q&cookbook=C` | The recipes of a view (`all`, `recent`, `top`, `favorites`, `uncategorized`, `category:<uid>`), searched and sorted (`name`, `rating`, `recent`, `total`), with the categories and cookbooks |
| `GET /api/recipe/<uid>/groceries?list=L&scale=S&units=U` | The lines for the grocery list, with their aisles and whether the pantry or the list `L` has them; the grocery lists |
| `POST /api/recipe/edit` | `{uid, field, value, i?, scale?, units?}`: one small edit, saved to Paprika; answers with the recipe |
| `POST /api/recipe/groceries` | `{uid, list, items, scale, units}`: the chosen lines onto a list |
| `GET /api/recipe/<uid>?scale=S&units=U` | One recipe without markup: its ingredients (scaled by `S`, in `us` or `metric` units when asked) and steps as rows, and what is crossed off and highlighted |
| `GET /api/photo/<uid>?size=s` | A recipe's photo as a greyscale PNG data address: `s` for the library, `l` for the recipe |
| `POST /api/recipe/mark` `{"uid", "ingredient" or "step"}` | Cross an ingredient off or on, or highlight a step. Kept on the server, never sent to Paprika |
| `GET /api/timers` | The timers, each with `left`: milliseconds left as of the answer (0 or less: done) |
| `POST /api/timers/add` `{"name", "recipe", "step", "seconds"}` | A new timer, paused. `start`, `pause`, `remove` take `{"id"}`; `set` takes `{"id", "seconds"}`. Each answers with every timer |

Changes show in the next `state` at once and are sent to Paprika together a moment later. The recipes are read
only; `state` carries `recipes.version`, which moves when they change, and `timers.version` likewise. A recipe's
steps carry `pieces` (plain text and durations with their `seconds`) and `uses` (the ingredients a step names).

## The local check

`bash scripts/check.sh` runs the repository checks, the lint tools and the app's build, and prints one `CHECK`
line. CONTRIBUTING.md says when it is required.
