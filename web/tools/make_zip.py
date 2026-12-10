"""Builds the zip that a new player unpacks and starts.

    python3 web/tools/make_zip.py                  # writes dist/Spellbench-Web-<version>.zip
    python3 web/tools/make_zip.py some/folder      # writes it there instead
    python3 web/tools/make_zip.py --with-earlier   # also packs the earlier versions, for going back

The zip holds one folder, "Spellbench Web", with the app, the launcher, the Forge card scripts, the
licence and notices, and a read-me. Everything that goes in is named in this file; nothing else from
web/ or from the PC can end up in it. Pictures, music, the card back, the picture cache and backups
are personal material and are refused by file type even if someone adds them to the list.

The same inputs give the same zip, byte for byte (fixed order and dates).
"""
import hashlib, json, re, sys, zipfile
from pathlib import Path

WEB = Path(__file__).resolve().parent.parent
TOP = 'Spellbench Web'

# file types that may be packed; anything else stops the build
ALLOWED = {'.bat', '.ps1', '.html', '.txt', '.json'}
# these must stay plain ASCII with Windows line endings, or Windows PowerShell and cmd misread them
CRLF_ASCII = {'Start Spellbench Web.bat', 'spellbench-server.ps1', 'READ ME FIRST.txt'}


def app_version(html):
    m = re.search(r"const APP=\{name:'Spellbench Web',version:'([0-9][0-9a-z.\-]*)',date:'(\d{4}-\d{2}-\d{2})'", html)
    if not m:
        raise SystemExit('spellbench.html does not say which version it is (const APP=...)')
    return m.group(1), m.group(2)


def collect(with_earlier=False):
    """Returns (version, date, [(name in the zip, bytes)]) in the order they are packed."""
    vj = json.loads((WEB / 'versions.json').read_text(encoding='utf-8'))
    html = (WEB / 'spellbench.html').read_bytes()
    version, date = app_version(html.decode('utf-8'))
    newest = vj['versions'][0]
    if vj['latest'] != version or newest['v'] != version or newest['file'] != 'spellbench.html':
        raise SystemExit(f'versions.json says the newest is {vj["latest"]}, spellbench.html says it is {version}')

    files = []
    readme = (WEB / 'package' / 'READ ME FIRST.txt').read_bytes().decode('ascii')
    title = f'Spellbench Web {version}'
    readme = readme.replace('Spellbench Web @VERSION@\r\n====================', title + '\r\n' + '=' * len(title))
    if '@' in readme.split('\r\n')[0]:
        raise SystemExit('the read-me still holds a placeholder')
    files.append(('READ ME FIRST.txt', readme.encode('ascii')))
    for name in ['Start Spellbench Web.bat', 'spellbench-server.ps1', 'spellbench.html', 'LICENSE.txt', 'NOTICES.txt']:
        files.append((name, (WEB / name).read_bytes()))

    if with_earlier:
        listed = vj
        for v in vj['versions'][1:]:
            if not re.fullmatch(r'spellbench-web-[0-9][0-9a-z.\-]*\.html', v['file']):
                raise SystemExit(f'unexpected file name in versions.json: {v["file"]}')
            files.append((v['file'], (WEB / v['file']).read_bytes()))
    else:
        listed = {'latest': version, 'versions': [newest]}
    files.append(('versions.json', (json.dumps(listed, indent=1) + '\n').encode('utf-8')))

    forge = sorted(p for p in (WEB / 'forge').iterdir() if re.fullmatch(r'cards-[a-z_]\.json|tokens\.json|LICENSE\.txt|README\.txt', p.name))
    if len(forge) < 29:
        raise SystemExit('the forge folder is incomplete')
    files += [('forge/' + p.name, p.read_bytes()) for p in forge]
    for name in ['mats/README.txt', 'packs/README.txt', 'soundtrack/README.txt']:
        files.append((name, (WEB / name).read_bytes()))

    checked = []
    for name, data in files:
        ext = Path(name).suffix.lower()
        if ext not in ALLOWED:
            raise SystemExit(f'{name}: files of type {ext or "(none)"} are not packed')
        if ext == '.txt':            # read-mes and licences open in Notepad: Windows line endings throughout
            data = data.replace(b'\r\n', b'\n').replace(b'\n', b'\r\n')
        if name in CRLF_ASCII:
            if any(b > 127 for b in data) or re.search(rb'(?<!\r)\n', data) or b'\r\n' not in data:
                raise SystemExit(f'{name} must be plain ASCII with Windows line endings')
        if ext == '.html' and re.search(rb'data:(image|audio|video|font)/', data):
            raise SystemExit(f'{name} has a picture or sound built into it')
        checked.append((name, data))
    return version, date, checked


def build(out_dir, with_earlier=False):
    version, date, files = collect(with_earlier)
    y, m, d = (int(x) for x in date.split('-'))
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    out = out_dir / f'Spellbench-Web-{version}.zip'
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for name, data in files:
            zi = zipfile.ZipInfo(f'{TOP}/{name}', date_time=(y, m, d, 12, 0, 0))
            zi.compress_type = zipfile.ZIP_DEFLATED
            zi.external_attr = 0o644 << 16
            z.writestr(zi, data, compresslevel=9)
    return out, version, files


if __name__ == '__main__':
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    out, version, files = build(args[0] if args else WEB.parent / 'dist', '--with-earlier' in sys.argv)
    for name, data in files:
        print(f'  {len(data):>9,}  {name}')
    print(f'{out}  ({out.stat().st_size:,} bytes, {len(files)} files, version {version})')
    print('sha256', hashlib.sha256(out.read_bytes()).hexdigest())
