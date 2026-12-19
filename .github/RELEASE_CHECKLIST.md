Release checklist for rmPaprika. One list for every release: tick each item as it happens and close this issue
when the release is live. The flow in short is in CONTRIBUTING.md under "Making a release"; the rules are in
STANDARDS.md.

## Before the version bump

- [ ] The local check passes with zero warnings: `bash scripts/check.sh`; Lint and CI are green on `main`
  (`gh run list --branch main --limit 5`).
- [ ] The app of this version has run on a device against rmfakecloud-rs, installed by the steps of
  `docs/INSTALL.md`. The reMarkable's software version is in the README's compatibility table.
- [ ] Run on the device since the last change to it: a tick each way, a move each way, an item added to a grocery
  list and one to the pantry, a rename, a delete, a change made on a phone arriving by itself.
- [ ] `CHANGELOG.md` has everything user-facing under `## Unreleased`, each line naming its part.
- [ ] `docs/INSTALL.md` matches this version and the Paprika page of rmfakecloud-rs.
- [ ] The release gate passes: `python scripts/check_repo.py --release` (nothing private, no attribution form, no
  dash, one version in every part, `## Unreleased` first in the CHANGELOG, the hero screenshot, the icon and the
  social preview present).
- [ ] `.provenance` names every file with an origin outside the repository.
- [ ] The frozen identity in CONTRIBUTING.md is unchanged, or the CHANGELOG states the migration.

## The bump and the tag

- [ ] `python scripts/bump_version.py <version> --dry`, then without `--dry`: the app and CHANGELOG.md updated,
  commit `Release <version>`, `main` pushed.
- [ ] A first release, or the workflows changed since the last one: Build and release run by hand on `main`
  (artifacts only) and its files checked.
- [ ] Approval for the tag recorded with its date.
- [ ] `python scripts/bump_version.py <version> --tag`, then `git push origin v<version>`; or Build and release run
  by hand with the version typed in (a `-rc.N` version first for a pre-release).
- [ ] The release run is green on every job with zero warnings.

## After

- [ ] The release page is not a draft; its title is the tag (`v<version>`); it holds
  `rmpaprika-<version>-remarkable.zip` and `SHA256SUMS.txt`; the notes are the CHANGELOG section plus the footer.
- [ ] The app from the release's zip opens on the reMarkable.
- [ ] The pin of the app in rmfakecloud-rs (`ui/src/ui/clientFiles.js`) names this version.
- [ ] One file downloaded on another machine; its digest equals its line in `SHA256SUMS.txt`;
  `gh attestation verify <file> --repo MaymiPR/rmPaprika` passes.
- [ ] The README's badges show the new version.
- [ ] First release only: the social preview uploaded and the repository settings applied (description, topics,
  squash merge, delete head branches on merge, rulesets protecting main and the release tags, secret scanning,
  private vulnerability reporting, GitHub-owned actions only).
- [ ] This issue closed.
