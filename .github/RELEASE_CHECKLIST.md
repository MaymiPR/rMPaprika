Release checklist for rMPaprika. One list for every release: tick each item as it happens and close this issue
when the release is live. The flow in short is in CONTRIBUTING.md under "Making a release"; the rules are in
STANDARDS.md.

## Before the version bump

- [ ] The local check passes with zero warnings, with the image: `bash scripts/check.sh --image`; on a public
  repository Lint and CI are green on `main` (`gh run list --branch main --limit 5`).
- [ ] Both parts of this version have run on a device, installed by the steps of `docs/INSTALL.md`: the server from
  its image, the app from its zip. The reMarkable's software version is in the README's compatibility table.
- [ ] Run on the device since the last change to it: a tick each way, a move each way, an item added by keyboard
  and one by pen, a rename, a delete, a change made on a phone arriving by itself.
- [ ] `server/tools/paprika_check.py` passes inside the container.
- [ ] `CHANGELOG.md` has everything user-facing under `## Unreleased`, each line naming its part.
- [ ] `docs/INSTALL.md` matches the files of this version: the compose example, the env example, the settings table.
- [ ] The release gate passes: `python scripts/check_repo.py --release` (nothing private, no attribution form, no
  dash, one version in every part, `## Unreleased` first in the CHANGELOG, the hero screenshot, the icon and the
  social preview present).
- [ ] `.provenance` names every file with an origin outside the repository; the README's License section names
  every dependency the image holds.
- [ ] The frozen identity in CONTRIBUTING.md is unchanged, or the CHANGELOG states the migration.

## The bump and the tag

- [ ] `python scripts/bump_version.py <version> --dry`, then without `--dry`: every part and CHANGELOG.md updated,
  commit `Release <version>`, `main` pushed.
- [ ] A first release, or the workflows changed since the last one: Build and release run by hand on `main`
  (artifacts only) and its files checked.
- [ ] Approval for the tag recorded with its date.
- [ ] `python scripts/bump_version.py <version> --tag`, then `git push origin <version>`; or Build and release run by
  hand with the version typed in (a `-rc.N` version first for a pre-release).
- [ ] The release run is green on every job with zero warnings.

## After

- [ ] The release page is not a draft; its title is the version; it holds
  `rmpaprika-<version>-remarkable.zip`, `SHA256SUMS.txt` and `VERSIONS.txt`; the notes are the CHANGELOG section plus the footer.
- [ ] `docker pull ghcr.io/maymipr/rmpaprika:<version>` works on amd64 and on arm64, and `latest` is this version.
  First release only: the package is set to public.
- [ ] The app from the release's zip opens on the reMarkable.
- [ ] One file downloaded on another machine; its digest equals its line in `SHA256SUMS.txt`;
  `gh attestation verify <file> --repo MaymiPR/rMPaprika` passes.
- [ ] The README's badges show the new version.
- [ ] First release only: the social preview uploaded and the repository settings applied (description, topics,
  squash merge, delete head branches on merge, rulesets protecting main and the release tags, secret scanning,
  private vulnerability reporting, GitHub-owned actions only).
- [ ] This issue closed.
