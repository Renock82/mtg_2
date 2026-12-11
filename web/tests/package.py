"""The zip for new players (tools/make_zip.py): what is in it and what is not, then a first start the way a
   new player gets it: unpacked into an empty folder, opened in a browser that has never seen Spellbench."""
import importlib.util, json, re, shutil, sys, tempfile, urllib.request, zipfile
from pathlib import Path
from bench import Bench, Checks, WEB, BASE, ERA, sync_playwright

spec = importlib.util.spec_from_file_location('make_zip', WEB / 'tools' / 'make_zip.py')
mz = importlib.util.module_from_spec(spec); spec.loader.exec_module(mz)

C = Checks('the zip for new players')
tmp = Path(tempfile.mkdtemp(prefix='spellbench-zip-'))
try:
    out, ver, _ = mz.build(tmp / 'a')
    again, _, _ = mz.build(tmp / 'b')
    C.ok('the same inputs give the same zip, byte for byte', out.read_bytes() == again.read_bytes())
    z = zipfile.ZipFile(out)
    names = z.namelist()
    C.ok('the zip is sound', z.testzip() is None and out.name == f'Spellbench-Web-{ver}.zip', out.name)
    C.ok('everything sits in one folder, "Spellbench Web"', all(n.startswith('Spellbench Web/') for n in names))
    rel = [n[len('Spellbench Web/'):] for n in names]
    other = [n for n in rel if Path(n).suffix not in ('.bat', '.ps1', '.html', '.txt', '.json')]
    C.ok('only the app, the launcher, card scripts, licences and read-mes', not other, other)
    personal = [n for n in rel if re.search(r'\.(jpe?g|png|webp|gif|svg|mp3|m4a|mp4|aac|ogg|oga|opus|wav|flac|webm)$|^(backups|cache|mat-originals|pack-originals|tests|tools)/|cardback', n, re.I)]
    C.ok('no pictures, music, card back, picture cache, backups or tools', not personal, personal)
    must = ['READ ME FIRST.txt', 'Start Spellbench Web.bat', 'spellbench-server.ps1', 'spellbench.html', 'LICENSE.txt', 'NOTICES.txt', 'versions.json',
            'forge/LICENSE.txt', 'forge/README.txt', 'forge/cards-a.json', 'forge/cards-s.json', 'forge/tokens.json', 'mats/README.txt', 'packs/README.txt', 'soundtrack/README.txt']
    missing = [m for m in must if m not in rel]
    C.ok('nothing a new player needs is missing', not missing, missing)
    get = lambda n: z.read('Spellbench Web/' + n)
    C.ok('the launcher is the one in web/, byte for byte', all(get(n) == (WEB / n).read_bytes() for n in ['Start Spellbench Web.bat', 'spellbench-server.ps1']))
    C.ok('the app is the newest one in web/, byte for byte', get('spellbench.html') == (WEB / 'spellbench.html').read_bytes())
    lf = [n for n in rel if Path(n).suffix in ('.bat', '.ps1', '.txt') and (re.search(rb'(?<!\r)\n', get(n)) or any(b > 127 for b in get(n)))]
    C.ok('launcher and text files are plain ASCII with Windows line endings', not lf, lf)
    readme = get('READ ME FIRST.txt').decode('ascii')
    C.ok('the read-me names this version and says to unpack first', readme.startswith(f'Spellbench Web {ver}\r\n') and 'Extract All' in readme and 'Start Spellbench Web.bat' in readme and '@' not in readme)
    vj = json.loads(get('versions.json'))
    C.ok('versions.json lists this version only', vj['latest'] == ver and [v['file'] for v in vj['versions']] == ['spellbench.html'], vj)
    lic, notices = get('LICENSE.txt').decode('ascii'), get('NOTICES.txt').decode('ascii')
    C.ok('the licence is the GNU GPL, version 3', 'GNU GENERAL PUBLIC LICENSE' in lic[:200] and 'Version 3, 29 June 2007' in lic[:200] and get('forge/LICENSE.txt') == get('LICENSE.txt'))
    C.ok('the notices carry the GPL statement, the MIT notice for the booster data, Forge, Scryfall and the fan-content note',
         all(x in notices for x in ['GNU General Public License, version 3', 'WITHOUT ANY WARRANTY', 'MIT License', 'Copyright (c) 2015-2023 Tomasz Wegrzanowski',
                                    'Permission is hereby granted, free of charge', 'Card-Forge/forge', 'Scryfall', 'unofficial Fan Content']))
    whole = b'\n'.join(get(n) for n in rel if not n.startswith('forge/cards-'))
    keys = re.findall(rb'sk-[A-Za-z0-9_\-]{20,}|AIza[0-9A-Za-z_\-]{30,}|xai-[A-Za-z0-9]{20,}|ghp_[A-Za-z0-9]{20,}', whole)
    C.ok('no keys or tokens anywhere', not keys, keys[:2])
    fixed = [n for n in rel if not n.startswith('forge/cards-') and re.search(rb'C:\\+MTG|C:/MTG', get(n))]
    C.ok('nothing names a folder on the author\'s computer', not fixed, fixed)

    z.extractall(tmp / 'unpacked')
    root = tmp / 'unpacked' / 'Spellbench Web'
    ERA.update(keys='both', pics='2026', back=True)                  # Scryfall as it answers in late 2026, stood in for
    with sync_playwright() as p:
        B = Bench(p, root=root, store={'spellbench.immTip': None}, keep_note=True); pg = B.pg; pg.wait_for_timeout(1200)
        try:
            from_zip = urllib.request.urlopen(BASE + 'READ%20ME%20FIRST.txt', timeout=3).read() == get('READ ME FIRST.txt')
        except Exception as e:
            from_zip = False
        if not C.ok('the app is served from the unpacked folder', from_zip and B.ev('APP.version') == ver, 'is another server already running on this port?'):
            B.close(); C.done()
        note = B.ev('(()=>{const n=document.getElementById("vernote"); return n?{cls:n.className,text:n.innerText}:null;})()')
        C.ok('a first start is greeted with a welcome, not an update note', B.ev('FIRST_START') is True and bool(note) and note['cls'] == 'welcome' and 'WELCOME' in note['text'].upper() and 'UPDATED' not in note['text'].upper() and 'backed up first' not in note['text'], note)
        C.ok('the version is at the top left', B.ev('document.getElementById("brandver").textContent') == 'v' + ver and B.ev('APP.archived') is False)
        C.ok('the zip brings no card back, and the Magic card back arrives from Scryfall', not [n for n in rel if 'cardback' in n.lower()] and B.ev('document.documentElement.dataset.cardback') == 'scryfall')
        pg.click('[data-vn="about"]'); pg.wait_for_timeout(400)
        about = B.ev('document.getElementById("sheet").innerText')
        C.ok('About gives the licence, no warranty, the fan-content notice and the sources', all(x in about for x in ['GNU General Public License, version 3', 'no warranty', 'unofficial Fan Content', 'Forge', 'Scryfall', 'mtg.wtf', ver]), about[:200])
        got = B.ev('Promise.all(["LICENSE.txt","NOTICES.txt"].map(u=>fetch(u).then(r=>r.ok?r.text():"")))')
        C.ok('and its links open the licence and the notices', 'GNU GENERAL PUBLIC LICENSE' in got[0] and 'MIT License' in got[1])
        pg.click('[data-modal-close]')
        pg.click('#brandbtn'); pg.wait_for_timeout(250)
        items = B.ev('[...document.querySelectorAll("#menu button")].map(b=>b.textContent)')
        C.ok('About is in the Spellbench menu', any('About Spellbench Web' in x for x in items), items)
        pg.keyboard.press('Escape')
        B.ev('openVersions()'); pg.wait_for_timeout(600)
        vs = B.ev('({rows:document.querySelectorAll(".verrow").length,text:document.getElementById("sheet").innerText})')
        C.ok('Versions shows this version and no earlier ones', vs['rows'] == 1 and ver in vs['text'] and 'No earlier versions' in vs['text'], vs['rows'])
        pg.click('[data-modal-close]')
        said = ''
        for opener in ['openBackups()', 'openMusic()', 'openFxSettings()']:
            B.ev(opener); pg.wait_for_timeout(400); said += B.ev('document.getElementById("sheet").innerText'); B.ev('closeModal()')
        C.ok('Backups and Music speak of folders next to Spellbench', 'backups folder next to Spellbench' in said and 'soundtrack folder next to it' in said and 'C:\\' not in said)
        B.ev('verWelcome()')                                          # put the note back: it must step aside for the match
        B.start('ai')
        C.ok('the card scripts load from the unpacked forge folder', B.ev('Object.keys(FORGE.scripts).length') > 20, B.ev('Object.keys(FORGE.scripts).length'))
        C.ok('the welcome steps aside when the match takes the screen', not B.ev('!!document.getElementById("vernote")'))
        C.ok('with no mats folder pictures the table uses its own felt', B.ev('fetch("mats/index.json").then(r=>r.json())') == [] and 'mat' not in B.ev('document.querySelector("#gboard").className').split())
        acts, trace = B.play(max_acts=60, secs=150)
        C.ok('a first game against the computer gets going', acts >= 25 and not any(t.startswith('STUCK') for t in trace), (acts, trace[-4:]))
        pg.goto(BASE + 'spellbench.html?again#decks'); pg.wait_for_timeout(1500)
        C.ok('the second start is not a first start any more', B.ev('FIRST_START') is False and not B.ev('!!document.getElementById("vernote")'))
        C.ok('no page errors', not B.errs, B.errs[:3]); C.ok('no warnings', not B.warns, B.warns[:3])
        B.close()
finally:
    shutil.rmtree(tmp, ignore_errors=True)
C.done()
