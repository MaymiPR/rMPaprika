"""Repository checks: every tracked text file against the hygiene and documentation rules of STANDARDS.md.

    python scripts/check_repo.py              # every rule below; exit 1 on any finding
    python scripts/check_repo.py --release    # also the release rules
    python scripts/check_repo.py --fix        # rewrite the W findings (trailing whitespace, stray CRLF), then check

Each finding prints as `path:line: rule: text`. The files are the ones `git ls-files` lists; a file with a null byte
in its first 8 KB is binary and skipped. Rules:

    P  an absolute or machine path: a drive letter, a colon, a slash and Users; /Users/ or /home/ and a name
       (the reMarkable's own /home/root is a fact of the device and passes)
    A  a network address of a real machine: an IPv4 address outside the ones a document may name (loopback, the
       unspecified address, the reMarkable's USB address 10.11.99.1, the documentation ranges of RFC 5737; a line that
       names a software version is not read for addresses), a tailnet
       name (*.ts.net) or a private-use host name other than the example ones
    S  a secret: a value after a key that names a token, password, secret or key in an env, YAML, JSON or QML
       file, unless the value is empty or a placeholder (CHANGE_ME, <...>, an example word)
    Q  an attribution or quotation form: a co-author or session trailer, a request credited to a person, a
       transcript line that starts with User and a colon
    E  an e-mail address other than a users.noreply.github.com address
    D  an em or en dash in any text file; Markdown only: a heading that is a date or names a round, session, log,
       diary or progress, and a line that starts with an ISO date and a colon
    W  trailing whitespace; CRLF line endings
    V  the versions disagree: every file bump_version.py writes holds the same version; or a tag is read or made
       other than as v and the bare version (v1.2.0, v1.2.0-rc.1; the bare form is still read)
    T  a QML Text, Label, TextEdit or TextArea that does not read its text as plain text: text from Paprika or the
       server is never read as markup. Its own textFormat (not one in a comment) is Text.PlainText (TextEdit.PlainText),
       or Text.StyledText with a comment "// escaped by name()" naming the function of the file that escaped the text.
       The rule checks itself against QML_CASES.
    I  a QML file sets a padding but imports QtQuick older than 2.7, which has none (the reMarkable refuses the file)

Licence texts (LICENSE, COPYING, THIRD-PARTY-NOTICES) and CODE_OF_CONDUCT.md are verbatim third-party text: the
P, Q, E and D rules skip them. --release also requires `## Unreleased` as the first section of CHANGELOG.md, and
real images: docs/screenshots/hero.png, docs/branding/<id>-icon.png and docs/branding/<id>-social.png exist.
Standard library only.
"""
import argparse, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'scripts'))
from bump_version import PROJECT_ID, read_versions, tag_of, version_of  # noqa: E402

VERBATIM = re.compile(r'(^|/)(LICENSE|COPYING|THIRD-PARTY-NOTICES[^/]*|CODE_OF_CONDUCT\.md|package-lock\.json)$')
GENERATED = re.compile(r'(^|/)package-lock\.json$')
P_RULE = re.compile(r'[A-Za-z]:[\\/]Users\b|/Users/[A-Za-z]|/home/(?!root\b)[A-Za-z]')
IPV4 = re.compile(r'(?<![\d.])(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})(?![\d.])')
OK_IP = re.compile(r'^(127\.0\.0\.\d+|0\.0\.0\.0|10\.11\.99\.1|192\.0\.2\.\d+|198\.51\.100\.\d+|203\.0\.113\.\d+|255\.255\.\d+\.\d+)$')
SOFTWARE = re.compile(r'(?i)software|firmware|version|paper pro')
HOSTS = re.compile(r'\b[\w-]+(?:\.[\w-]+)*\.ts\.net\b|\b[\w-]+\.(?:lan|home|internal)\b', re.I)
SECRET_KEY = re.compile(r'''(?ix) \b([\w.-]*(?:token|password|passwd|secret|api_?key|passphrase)[\w.-]*) \s*[:=]\s* ["']?([^\s"',#}]+)''')
PLACEHOLDER = re.compile(r'(?i)^(change[_-]?me.*|paste-.*|<.*>|\$\{?.*|example.*|your[_-].*|x{3,}|\.{3}|…|true|false|null|none|""|\'\'|\{\{.*)$')
SECRET_FILES = re.compile(r'(\.env|env\.example|\.ya?ml|\.json|\.qml|\.conf)$')
Q_RULE = re.compile(r'(?i)^\s*(co-authored-by|claude-session|signed-off-by)\s*:|^User:\s|\bthe (owner|user) (asked|said|wants|told)\b')
EMAIL = re.compile(r'[\w.+-]+@[\w-]+(?:\.[\w-]+)*\.[A-Za-z]{2,}\b')
OK_EMAIL = re.compile(r'(?i)@users\.noreply\.github\.com$|@example\.(com|org|net)$|^git@github\.com$')
DASH = re.compile('[–—]')
D_HEAD = re.compile(r'(?i)^#+\s*(\d{4}-\d{2}-\d{2}\b|.*\b(session|round \d|diary|progress|worklog|log of)\b)')
D_LINE = re.compile(r'^\d{4}-\d{2}-\d{2}\s*:')
QT_IMPORT = re.compile(r'^import QtQuick (\d+)\.(\d+)\s*$', re.M)
PADDING = re.compile(r'\b(?:left|right|top|bottom)?[pP]adding\s*:')
# a tag or a typed version, and the bare version it names (None: not a version)
TAG_CASES = [('v1.2.0', '1.2.0'), ('1.2.0', '1.2.0'), ('v1.2.0-rc.1', '1.2.0-rc.1'), ('1.0.0-rc.1', '1.0.0-rc.1'),
             (' v2.10.3 ', '2.10.3'), ('vv1.2.0', None), ('V1.2.0', None), ('v1.2', None), ('release-1.2.0', None),
             ('v1.2.0-beta', None), ('', None)]


def tracked():
    out = subprocess.run(['git', '-C', ROOT, 'ls-files', '-z', '--cached', '--others', '--exclude-standard'],
                         capture_output=True, check=True).stdout.decode()
    return sorted(p for p in out.split('\0') if p and os.path.isfile(os.path.join(ROOT, p)))


# the elements that show text and read it as markup unless told otherwise; TextInput and TextField show plain text only
QML_TEXT = re.compile(r'(?<![\w.])(Text|Label|TextEdit|TextArea)\s*\{')
# StyledText passes only with a comment in the element that names the function escaping its text, which must exist
ESCAPED = re.compile(r'//\s*escaped by (\w+)\(\)')


def strip_comments(text):
    """The text with every comment blanked out, strings kept: offsets and line numbers stay as they were."""
    out, i, quote = list(text), 0, None
    while i < len(text):
        c = text[i]
        if quote:
            if c == '\\':
                i += 2
                continue
            if c == quote or c == '\n':
                quote = None
        elif c in '"\'`':
            quote = c
        elif text.startswith('//', i) or text.startswith('/*', i):
            stop = text.find('\n', i) if text[i + 1] == '/' else text.find('*/', i + 2) + 2
            stop = len(text) if stop < (2 if text[i + 1] == '*' else 0) else stop
            for k in range(i, stop):
                if out[k] != '\n':
                    out[k] = ' '
            i = stop
            continue
        i += 1
    return ''.join(out)


def qml_texts(raw):
    """(line, reason) for each text element whose own block (nested elements left out) does not read its text as
    plain text: textFormat must be Text.PlainText (TextEdit.PlainText for a TextEdit or TextArea), or StyledText with
    an `// escaped by name()` comment naming a function of the file. Comments do not count as settings."""
    # comments blanked, and the insides of strings too, so neither is read as an element or a setting
    text = re.sub(r'"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'', lambda q: q.group(0)[0] + ' ' * (len(q.group(0)) - 2) + q.group(0)[-1],
                  strip_comments(raw))
    out = []
    for m in QML_TEXT.finditer(text):
        depth, i, own, quote = 1, m.end(), [], None
        while i < len(text) and depth:
            c = text[i]
            if quote:
                if c == '\\':
                    i += 1
                elif c == quote:
                    quote = None
            elif c in '"\'':
                quote = c
            elif c == '{':
                depth += 1
            elif c == '}':
                depth -= 1
            if depth == 1 and not quote:
                own.append(c)
            i += 1
        line = text.count('\n', 0, m.start()) + 1
        found = re.findall(r'\btextFormat\s*:\s*([\w.]+)', ''.join(own))
        if not found:
            out.append((line, f'a {m.group(1)} without textFormat'))
        elif any(f.split('.')[-1] == 'StyledText' for f in found):
            mark = ESCAPED.search(raw[m.start():i])
            if not mark or not re.search(r'\bfunction\s+' + mark.group(1) + r'\s*\(', text):
                out.append((line, f'a {m.group(1)} with StyledText and no "// escaped by name()" naming the escaping'))
        elif any(f.split('.')[-1] != 'PlainText' for f in found):
            out.append((line, f'a {m.group(1)} with textFormat {found[0]}, not PlainText'))
    return out


# (QML, how many findings): the T rule checked against itself
QML_CASES = [('Text { text: x; textFormat: Text.PlainText }', 0),
             ('Text { text: x }', 1),
             ('Text { text: x; textFormat: Text.RichText }', 1),
             ('Text { text: x; textFormat: Text.AutoText }', 1),
             ('Text { text: x // textFormat: Text.PlainText\n }', 1),
             ('Text { text: x /* textFormat: Text.PlainText */ }', 1),
             ('Label { text: x }', 1),
             ('TextEdit { text: x; textFormat: TextEdit.PlainText }', 0),
             ('TextArea { text: x }', 1),
             ('TextInput { text: x }', 0),
             ('Text { text: x; textFormat: Text.StyledText }', 1),
             ('Text { text: esc(x); textFormat: Text.StyledText // escaped by esc()\n }\nfunction esc(t) {}', 0),
             ('Text { text: x; textFormat: Text.StyledText // escaped by nothing()\n }', 1),
             ('Item { Text { textFormat: Text.PlainText } }', 0),
             ('Text { Text { textFormat: Text.PlainText } }', 1),
             ('Text { text: "Text { x }"; textFormat: Text.PlainText }', 0),
             ('MyText { text: x }', 0),
             ('component Field: Rectangle { Text { textFormat: Text.PlainText } }', 0)]


def check_file(path, fix, findings):
    full = os.path.join(ROOT, path)
    with open(full, 'rb') as fh:
        raw = fh.read()
    if b'\0' in raw[:8192]:
        return
    text = raw.decode('utf-8', errors='replace')
    if GENERATED.search(path):
        return
    if fix and ('\r\n' in text or re.search(r'[ \t]+$', text, re.M)):
        text = re.sub(r'[ \t]+$', '', text.replace('\r\n', '\n'), flags=re.M)
        with open(full, 'w', encoding='utf-8', newline='\n') as fh:
            fh.write(text)
    verbatim = bool(VERBATIM.search(path))
    markdown = path.lower().endswith('.md')
    me = path == 'scripts/check_repo.py'

    def add(n, rule, what):
        findings.append(f'{path}:{n}: {rule}: {what.strip()[:120]}')

    if path.endswith('.qml'):
        for n, why in qml_texts(text):
            add(n, 'T', why)
    for n, line in enumerate(text.split('\n'), start=1):
        if line.endswith('\r'):
            add(n, 'W', 'CRLF line ending')
        elif line != line.rstrip():
            add(n, 'W', 'trailing whitespace')
        if verbatim or me:
            continue
        if P_RULE.search(line):
            add(n, 'P', line)
        for m in IPV4.finditer(line):
            if SOFTWARE.search(line):
                continue                # a software version of the reMarkable has four numbers too
            if all(int(g) < 256 for g in m.groups()) and not OK_IP.match(m.group(0)):
                add(n, 'A', m.group(0))
        for m in HOSTS.finditer(line):
            if 'example' not in m.group(0).lower():
                add(n, 'A', m.group(0))
        if SECRET_FILES.search(path):
            m = SECRET_KEY.search(line)
            if m and not line.lstrip().startswith(('#', '//')) and not PLACEHOLDER.match(m.group(2)) and len(m.group(2)) >= 12:
                add(n, 'S', m.group(1) + ' has a value')
        if Q_RULE.search(line):
            add(n, 'Q', line)
        for m in EMAIL.finditer(line):
            if not OK_EMAIL.search(m.group(0)):
                add(n, 'E', m.group(0))
        if DASH.search(line):
            add(n, 'D', 'em or en dash: ' + line)
        if markdown and (D_HEAD.match(line) or D_LINE.match(line)):
            add(n, 'D', line)
    if path.endswith('.qml') and not me:
        m = QT_IMPORT.search(text)
        pad = PADDING.search(text)
        if m and pad and (int(m.group(1)), int(m.group(2))) < (2, 7):
            add(text.count('\n', 0, pad.start()) + 1, 'I', 'a padding needs QtQuick 2.7 or later: ' + m.group(0))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--release', action='store_true')
    ap.add_argument('--fix', action='store_true')
    args = ap.parse_args()
    findings = []
    for path in tracked():
        check_file(path, args.fix, findings)
    versions = read_versions()
    if len(set(versions.values())) > 1:
        findings.append('versions: V: ' + ', '.join(f'{k} {v}' for k, v in versions.items()))
    for name, bare in TAG_CASES:
        if version_of(name) != bare or (bare and tag_of(name) != 'v' + bare):
            findings.append(f'scripts/bump_version.py: V: {name!r} reads as {version_of(name)!r}, expected {bare!r}')
    for qml, n in QML_CASES:
        got = len(qml_texts(qml))
        if got != n:
            findings.append(f'scripts/check_repo.py: T: {qml!r} gives {got} finding(s), expected {n}')
    if args.release:
        log = open(os.path.join(ROOT, 'CHANGELOG.md'), encoding='utf-8').read()
        heads = [l for l in log.split('\n') if l.startswith('## ')]
        if not heads or heads[0].strip() != '## Unreleased':
            findings.append('CHANGELOG.md: release: the first section is not "## Unreleased"')
        for image in ('docs/screenshots/hero.png', f'docs/branding/{PROJECT_ID}-icon.png', f'docs/branding/{PROJECT_ID}-social.png'):
            if not os.path.isfile(os.path.join(ROOT, image)):
                findings.append(f'{image}: release: missing')
    for f in findings:
        print(f)
    print(f'check_repo: {len(findings)} finding(s)')
    return 1 if findings else 0


if __name__ == '__main__':
    sys.exit(main())
