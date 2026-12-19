"""Write the project's version into every file that holds it, and date the CHANGELOG section.

    python scripts/bump_version.py 1.2.0 --dry     # show what would change
    python scripts/bump_version.py 1.2.0           # write, and commit "Release 1.2.0"
    python scripts/bump_version.py 1.2.0 --tag     # create the annotated tag v1.2.0 on the release commit (not pushed)
    python scripts/bump_version.py 1.2.0-rc.1 --tag   # a candidate of 1.2.0: tagged v1.2.0-rc.1 on the same commit
    python scripts/bump_version.py --show          # print the version each file holds
    python scripts/bump_version.py --of v1.2.0     # print the bare version a tag or a typed version names

A version is never edited by hand. The files hold the bare version (1.2.0); its tag is v and the version (v1.2.0).
A version may be given with or without the v. The tag 1.0.0-rc.1, from before, keeps its bare form.
The commit and the tag carry the maintainer's no-reply identity. Nothing is pushed. Standard library only.
"""
import argparse, datetime, json, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
IDENTITY = ['-c', 'user.name=Maymi', '-c', 'user.email=159730528+MaymiPR@users.noreply.github.com']

# Project block: the project's id and the files that hold its version. (path, kind): kind "json" is the top-level
# "version" key (and the root package of a package-lock.json); any other kind is a regular expression whose first
# group is the version.
PROJECT_ID = 'rmpaprika'
VERSION_FILES = [
    ('remarkable/rmpaprika/ui/rmpaprika.qml', r'^\s*readonly property string appVersion: "([^"]+)"'),
]
RELEASE_FOOTER = """
**Holds:** the reMarkable app `rmpaprika-{version}-remarkable.zip`, an AppLoad app. Its server is the Paprika
integration of [rmfakecloud-rs](https://github.com/MaymiPR/rmfakecloud-rs).

**Tested on** the reMarkable Paper Pro Move only.

**Install:** follow [docs/INSTALL.md](https://github.com/MaymiPR/rmPaprika/blob/{tag}/docs/INSTALL.md). Every
file is listed in `SHA256SUMS.txt`.
"""
# Project block end


def _read(path):
    with open(os.path.join(ROOT, path), encoding='utf-8') as fh:
        return fh.read()


def _version_in(path, kind):
    text = _read(path)
    if kind == 'json':
        return json.loads(text).get('version')
    m = re.search(kind, text, re.M)
    return m.group(1) if m else None


def read_versions():
    return {path: _version_in(path, kind) for path, kind in VERSION_FILES}


def _write(path, kind, version):
    text = _read(path)
    if kind == 'json':
        # Only the root "version" (and the lock file's root package) changes; the layout of the file is kept.
        old = json.loads(text)['version']
        count = 2 if path.endswith('package-lock.json') else 1
        new = text.replace(f'"version": "{old}"', f'"version": "{version}"', count)
    else:
        m = re.search(kind, text, re.M)
        new = text[:m.start(1)] + version + text[m.end(1):]
    if new != text:
        with open(os.path.join(ROOT, path), 'w', encoding='utf-8', newline='\n') as fh:
            fh.write(new)
    return new != text


VERSION = r'\d+\.\d+\.\d+(?:-rc\.\d+)?'


def version_of(name):
    """The bare version a tag or a typed version names, with or without its leading v; None if it names none."""
    m = re.fullmatch(r'v?(' + VERSION + ')', (name or '').strip())
    return m.group(1) if m else None


def tag_of(version):
    """The release tag of a version: v and the bare version."""
    return 'v' + version_of(version)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('version', nargs='?')
    ap.add_argument('--dry', action='store_true')
    ap.add_argument('--tag', action='store_true')
    ap.add_argument('--show', action='store_true')
    ap.add_argument('--of', metavar='NAME', help='print the bare version NAME names, or fail')
    args = ap.parse_args()
    if args.of is not None:
        bare = version_of(args.of)
        if bare is None:
            sys.exit(f'not a version: {args.of}')
        print(bare)
        return 0
    if args.version and version_of(args.version):
        args.version = version_of(args.version)
    if args.show or not args.version:
        for path, v in read_versions().items():
            print(f'{v}\t{path}')
        return 0
    if not re.fullmatch(r'\d+\.\d+\.\d+(-rc\.\d+)?', args.version):
        sys.exit('the version is x.y.z or x.y.z-rc.N')
    git = lambda *a: subprocess.run(['git', '-C', ROOT, *a], check=True)
    if args.tag:
        # a candidate (1.2.0-rc.1) is tagged on the commit that holds its version (1.2.0)
        if set(read_versions().values()) != {args.version.split('-rc.')[0]}:
            sys.exit('the files do not hold this version: run without --tag first')
        tag = tag_of(args.version)
        git(*IDENTITY, 'tag', '-a', tag, '-m', tag)
        print(f'tag {tag} created; push it on approval: git push origin {tag}')
        return 0
    log = _read('CHANGELOG.md')
    dated = f'## {args.version} ({datetime.date.today().isoformat()})'
    final = '-' not in args.version
    if final and '## Unreleased' not in log:
        sys.exit('CHANGELOG.md has no "## Unreleased" section')
    for path, kind in VERSION_FILES:
        print(('would write ' if args.dry else 'write ') + path)
        if not args.dry:
            _write(path, kind, args.version)
    if final:
        print(('would date ' if args.dry else 'date ') + 'CHANGELOG.md: ' + dated)
        if not args.dry:
            with open(os.path.join(ROOT, 'CHANGELOG.md'), 'w', encoding='utf-8', newline='\n') as fh:
                fh.write(log.replace('## Unreleased', '## Unreleased\n\n' + dated, 1))
    if not args.dry:
        git('add', 'CHANGELOG.md', *[p for p, _ in VERSION_FILES])
        git(*IDENTITY, 'commit', '-m', f'Release {args.version}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
