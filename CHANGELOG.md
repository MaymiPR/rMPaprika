# Changelog

User-facing changes per version, newest first. `## Unreleased` collects the next release; `scripts/bump_version.py`
adds `## x.y.z (date)` under it, and `scripts/release_notes.py` publishes that section as the release notes. Under
each version: `### Highlights` (prose, optional), then `### New`, `### Improved`, `### Fixed`, `### Known issues`,
each only when it has content, with bullets `- **Topic:** what changed, naming the part`.

## Unreleased

### Highlights

The first public release: the server and the reMarkable app, installed from this repository's releases.

### New

- **Lists on the reMarkable (Server, reMarkable):** the pantry and the grocery lists by aisle, with ticking, moving between
  pantry and groceries, renaming, quantities and deleting.
- **Adding items (reMarkable):** a box above the pantry and above every grocery list takes one typed item after
  another.
- **Live updates (Server, reMarkable):** a change made in a Paprika app shows on the reMarkable by itself.

### Known issues

- **No official API:** the server uses the sync addresses of the Paprika apps and can stop working when Paprika
  changes them. `server/tools/paprika_check.py` tests them.
