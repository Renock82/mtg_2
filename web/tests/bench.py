"""Shared pieces of the Spellbench Web bench.

The bench opens web/spellbench.html in a real browser against a small stand-in for the launcher
(server.py) and a stand-in for Scryfall built from this repository's own card data, so it needs no
network and none of the personal material (pictures, mats, music) that lives only on the PC.
Cards without a cached picture show as text, which is all the tests need.

    pip install playwright && playwright install chromium      # once
    SB_CHROME=/usr/bin/google-chrome python3 play.py           # or use an installed Chrome
"""
import json, os, subprocess, sys, time, urllib.request
from pathlib import Path
from playwright.sync_api import sync_playwright  # noqa: F401  (re-exported for the tests)

HERE = Path(__file__).resolve().parent
WEB = HERE.parent
REPO = WEB.parent
PORT = int(os.environ.get('SB_PORT', '8765'))
BASE = f'http://127.0.0.1:{PORT}/'
CHROME = os.environ.get('SB_CHROME') or None

_cards = None


def cards():
    global _cards
    if _cards is None:
        allc = {c['name']: c for c in json.load(open(REPO / 'data' / 'cards_all.json', encoding='utf-8'))}
        ice = {v['name']: v for v in json.load(open(REPO / 'data' / 'printings' / 'ice.json', encoding='utf-8')).values()}
        _cards = (allc, ice)
    return _cards


def sf_card(name):
    """A Scryfall-shaped card object for a card name, or None."""
    allc, ice = cards()
    c = allc.get(name)
    if not c:
        return None
    pr = ice.get(name)
    num = pr['number'] if pr else '0'
    cid = ('ice-' + num) if pr else 'x-' + ''.join(ch for ch in name.lower() if ch.isalnum())
    o = {'object': 'card', 'id': cid, 'name': name, 'mana_cost': c['cost'], 'cmc': c['mv'], 'type_line': c['type'],
         'oracle_text': c['text'], 'colors': c['colors'], 'color_identity': list(c['ci']), 'set': 'ice' if pr else 'x',
         'collector_number': num, 'rarity': pr['rarity'] if pr else 'common', 'artist': (pr or {}).get('artist', ''),
         'legalities': {'vintage': 'legal', 'legacy': 'legal', 'commander': 'legal'},
         'image_uris': {'normal': f'https://cards.scryfall.io/normal/front/0/0/{cid}.jpg',
                        'art_crop': f'https://cards.scryfall.io/art_crop/front/0/0/{cid}.jpg'}}
    if c.get('power') not in ('', None):
        o['power'] = c['power']; o['toughness'] = c['toughness']
    return o


def _route(r):
    u = r.request.url
    if u.startswith(BASE):
        return r.continue_()
    if 'fonts.googleapis.com' in u:
        return r.fulfill(status=200, content_type='text/css', body='')
    if 'api.scryfall.com/cards/collection' in u:
        data, nf = [], []
        for i in json.loads(r.request.post_data)['identifiers']:
            c = sf_card(i.get('name', ''))
            (data if c else nf).append(c or i)
        return r.fulfill(status=200, content_type='application/json', body=json.dumps({'object': 'list', 'data': data, 'not_found': nf}))
    if 'api.scryfall.com/cards/named' in u:
        from urllib.parse import urlparse, parse_qs
        q = parse_qs(urlparse(u).query); c = sf_card((q.get('fuzzy') or q.get('exact') or [''])[0])
        return r.fulfill(status=200 if c else 404, content_type='application/json', body=json.dumps(c or {'object': 'error', 'status': 404, 'details': 'No card found.'}))
    if 'api.scryfall.com/cards/search' in u:
        return r.fulfill(status=200, content_type='application/json', body=json.dumps({'object': 'list', 'total_cards': 0, 'has_more': False, 'data': []}))
    if 'api.scryfall.com/sets' in u:
        return r.fulfill(status=200, content_type='application/json', body=json.dumps({'data': [
            {'code': 'ice', 'name': 'Ice Age', 'set_type': 'expansion', 'digital': False, 'card_count': 383, 'released_at': '1995-06-03', 'printed_size': 383}]}))
    return r.abort()


def ensure_server(root=None):
    """Start the stand-in launcher on web/ (or on `root`) unless something already answers on the port."""
    try:
        urllib.request.urlopen(BASE + 'api/ping', timeout=1).read(); return None
    except Exception:
        pass
    proc = subprocess.Popen([sys.executable, str(HERE / 'server.py'), str(root or WEB), str(PORT)], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    for _ in range(40):
        try:
            urllib.request.urlopen(BASE + 'api/ping', timeout=1).read(); return proc
        except Exception:
            time.sleep(0.15)
    raise RuntimeError('the stand-in launcher did not start')


# Cards in the fanned hand overlap and tilt, so a point inside a card's box can belong to its neighbour: those are
# clicked in the page (the click still goes through the app's own handlers). Everything else gets a real mouse click.
CLICK_POINT = '(()=>{const e=document.querySelector("[data-bench]"); if(!e) return null; if(e.closest(".ar-hand,.hand2")){e.click(); return "done";} const r=e.getBoundingClientRect(); const x0=Math.max(r.left,2), x1=Math.min(r.right,innerWidth-2), y0=Math.max(r.top,2), y1=Math.min(r.bottom,innerHeight-2); return [(x0+x1)/2,y0+(y1-y0)*.3];})()'


class Bench:
    """One browser page on the app. `store` seeds browser storage before the first load (None removes a key).
       `root` serves another folder than web/ (the unpacked zip, for instance)."""

    def __init__(self, p, w=1600, h=900, page='spellbench.html', store=None, scheme='dark', reduced=False, keep_note=False, root=None):
        self.server = ensure_server(root)
        kw = {'args': ['--no-sandbox', '--autoplay-policy=no-user-gesture-required']}
        if CHROME:
            kw['executable_path'] = CHROME
        self.b = p.chromium.launch(**kw)
        self.ctx = self.b.new_context(viewport={'width': w, 'height': h}, color_scheme=scheme, reduced_motion='reduce' if reduced else 'no-preference')
        st = {'spellbench.immTip': '1'}                                # no first-match tip unless a test asks for it
        st.update(store or {})
        self.ctx.add_init_script('(()=>{const s=%s; try{ if(!sessionStorage.getItem("_seeded")){ for(const k in s){ if(s[k]===null) localStorage.removeItem(k); else localStorage.setItem(k,s[k]); } sessionStorage.setItem("_seeded","1"); } }catch(e){} })()' % json.dumps(st))
        self.pg = self.ctx.new_page()
        self.errs, self.warns = [], []
        self.pg.on('pageerror', lambda e: self.errs.append(str(e)[:400]))
        self.pg.on('console', lambda m: self.warns.append(m.text[:400]) if m.type in ('warning', 'error') and 'ERR_FAILED' not in m.text and 'net::' not in m.text and 'Failed to load resource' not in m.text else None)
        self.pg.route('**/*', _route)
        self.pg.goto(BASE + page + '#decks')
        self.pg.wait_for_timeout(1500)
        if not keep_note:                                              # the "updated" note of a first run would sit over the table
            self.ev("(()=>{const n=document.getElementById('vernote'); if(n) n.remove();})()")

    def ev(self, js):
        return self.pg.evaluate(js)

    def start(self, mode='ai', a='ia-green', b='ia-black', speed=None):
        """Start an example game (mode 'ai' or 'watch', optionally at a watch speed) and load the driver."""
        self.ev(f"startExample('{mode}','{a}','{b}')")
        self.pg.wait_for_function('!!(S.game&&document.querySelector("#game"))', timeout=60000)
        if speed:
            self.ev(f'if(S.W) S.W.speed={speed}')
        self.pg.add_script_tag(path=str(HERE / 'driver.js'))
        self.pg.wait_for_timeout(2300)

    def click_marked(self):
        """Click what the driver marked, the way a person would (no scrolling, the visible part of the element)."""
        pt = self.ev(CLICK_POINT)
        if isinstance(pt, list):
            self.pg.mouse.click(pt[0], pt[1])
            self.pg.mouse.move(12, 300)                       # park the pointer where no card comes by

    def play(self, max_acts=400, secs=300, takeover=False):
        """Play the human seat with the driver until the game ends. Returns (actions, trace)."""
        acts = idle = 0; trace = []; t0 = time.time()
        while acts < max_acts and time.time() - t0 < secs:
            if takeover and self.ev('(()=>{const t=document.querySelector(\'[data-g="takeover"]\'); if(t){t.click(); return true;} return false;})()'):
                self.pg.wait_for_timeout(250); continue
            nx = self.ev('__next()')
            if nx == 'over':
                break
            if nx.startswith('click:'):
                idle = 0; acts += 1; trace.append(nx[6:]); self.click_marked(); self.pg.wait_for_timeout(120)
            else:
                idle += 1; self.pg.wait_for_timeout(110)
                if idle > 170:
                    trace.append('STUCK:' + nx); break
        return acts, trace

    def shot(self, path, wait=350):
        self.pg.wait_for_timeout(wait); self.pg.screenshot(path=str(path))

    def close(self):
        self.b.close()
        if self.server:
            self.server.terminate()


class Checks:
    """Collects pass/fail lines; exit code 1 if anything failed."""

    def __init__(self, title):
        self.title, self.bad = title, 0
        print(f'== {title}')

    def ok(self, name, cond, detail=''):
        print(('  ok   ' if cond else '  FAIL ') + name + (f'  [{detail}]' if detail != '' and (not cond or os.environ.get('SB_VERBOSE')) else ''))
        if not cond:
            self.bad += 1
        return cond

    def done(self):
        print(f'== {self.title}: ' + ('all passed' if not self.bad else f'{self.bad} FAILED'))
        sys.exit(1 if self.bad else 0)
