"""Pictures ahead of time: a set's pictures fetched in one go from the product list on the Sealed screen, and the
   pictures of both decks fetched in the background when a game starts. The launcher and Scryfall are stood in for,
   so this checks what Spellbench asks for and what it tells the player, not a real download."""
import json, re, urllib.request
from bench import Bench, Checks, BASE, ERA, sync_playwright

C = Checks('pictures ahead of time')
ROW = 'document.querySelector(".setdl").innerText'
TOAST = 'document.getElementById("toast").textContent'


def kept():
    return json.loads(urllib.request.urlopen(BASE + 'api/_bench/cache', timeout=3).read())


def fail_next(n):
    urllib.request.urlopen(BASE + f'api/_bench/fail?n={n}', timeout=3).read()


with sync_playwright() as p:
    ERA.update(keys='both', pics=None)
    B = Bench(p); pg = B.pg
    pg.goto(BASE + 'spellbench.html?s#sealed'); pg.wait_for_selector('.cart-row .setdl [data-dl]', timeout=20000)
    row = B.ev(ROW)
    C.ok('each product in the list offers the pictures of its set', 'Download the pictures of Ice Age' in row and '383' in row, row)
    B.ev('DL.gap=20; window.__sent=[]; (()=>{const f=window.fetch; window.fetch=function(u){ if(String(u).includes("api.scryfall.com")) __sent.push([performance.now(),String(u)]); return f.apply(this,arguments); };})()')
    n0 = len(kept())
    pg.click('[data-dl="0"]')
    pg.wait_for_function('DL.run&&DL.run.phase==="pics"', timeout=20000)
    busy = B.ev('({open:[...document.querySelectorAll("[data-sa=start1],[data-sa=startall]")].map(b=>b.disabled),stop:!!document.querySelector("[data-dl-stop]"),text:' + ROW + '})')
    C.ok('while it runs the row shows how far it is and can be stopped', busy['stop'] and bool(re.search(r'\d+ of 383', busy['text'])), busy)
    C.ok('and packs can still be opened meanwhile', busy['open'] == [False, False], busy['open'])
    pg.wait_for_function('!DL.run', timeout=120000); pg.wait_for_timeout(300)
    asked = kept()[n0:]
    C.ok('every card of the set is asked for, once', len(asked) == 383 and len({a['path'] for a in asked}) == 383, len(asked))
    C.ok('as its everyday picture, in the folder of its set', all(re.match(r'cache/ice/normal/\d+[a-z]? .+\.jpg$', a['path']) and '/normal/' in a['url'] for a in asked), asked[:2])
    C.ok('the row and a note say it is done', '✓ All 383 pictures of Ice Age are on this computer' in B.ev(ROW) and 'All 383 pictures' in B.ev(TOAST), B.ev(ROW))
    rec = json.loads(B.ev('localStorage.getItem("spellbench.setdl")'))
    C.ok('and it is remembered', rec.get('ice', {}).get('done') is True and rec['ice']['n'] == 383 and rec['ice']['miss'] == 0, rec)
    sent = B.ev('__sent'); gaps = [round(b[0] - a[0]) for a, b in zip(sent, sent[1:])]
    C.ok('the list of cards was read at Scryfall\'s pace: three pages, half a second apart', len(sent) == 3 and min(gaps) >= 500, gaps)

    # packs of that set then open without asking Scryfall for the list again
    B.ev('__sent.length=0; save("sb.packfx",false)'); pg.click('[data-sa="start1"]')
    pg.wait_for_function('S.sess&&S.sess.packs.length>=1&&!S.opening', timeout=30000)
    C.ok('a pack of that set then opens without another trip to Scryfall', B.ev('__sent.length') == 0 and B.ev('S.sess.packs[0].cards.length') >= 15, (B.ev('__sent'), B.ev('S.sess.packs[0].cards.length'), B.ev(TOAST)))
    C.ok('and its cards are on screen', B.ev('document.querySelectorAll("#sess .tile").length') >= 15)

    # stopped part way, then carried on
    B.ev('localStorage.removeItem("spellbench.setdl"); renderSealed()')
    n0 = len(kept())
    B.ev('(()=>{const t=setInterval(()=>{ if(DL.run&&DL.run.done>=40){DL.run.stop=true; clearInterval(t);} },3);})()')     # the stand-in answers at once, so stop from inside
    pg.click('[data-dl="0"]'); pg.wait_for_function('!DL.run', timeout=60000); pg.wait_for_timeout(200)
    got = len(kept()) - n0; row = B.ev(ROW)
    C.ok('stopped part way: it says how many are there and offers the rest', 40 <= got < 383 and 'Fetch the rest of the pictures' in row and f'{got} pictures are on this computer' in row.replace(',', ''), (got, row))
    C.ok('and does not call the set complete', json.loads(B.ev('localStorage.getItem("spellbench.setdl")'))['ice']['done'] is False)
    pg.click('[data-dl="0"]'); pg.wait_for_function('!DL.run', timeout=120000); pg.wait_for_timeout(200)
    C.ok('carried on: now it is complete', '✓ All 383 pictures' in B.ev(ROW), B.ev(ROW))

    # some pictures cannot be fetched
    fail_next(5); B.ev('localStorage.removeItem("spellbench.setdl"); renderSealed()')
    pg.click('[data-dl="0"]'); pg.wait_for_function('!DL.run', timeout=120000); pg.wait_for_timeout(200)
    row = B.ev(ROW); rec = json.loads(B.ev('localStorage.getItem("spellbench.setdl")'))['ice']
    C.ok('five pictures cannot be fetched: it says so and offers them again', rec['miss'] == 5 and rec['n'] == 378 and '5 could not be fetched' in row and B.ev('!!document.querySelector(".setdl [data-dl]")'), (rec, row))
    # nothing can be fetched
    fail_next(999); B.ev('localStorage.removeItem("spellbench.setdl"); renderSealed()')
    n0 = len(kept())
    pg.click('[data-dl="0"]'); pg.wait_for_function('!DL.run', timeout=60000); pg.wait_for_timeout(200)
    C.ok('nothing can be fetched: it gives up after a dozen tries and says why', 'could not be fetched. Check the internet connection' in B.ev(TOAST) and len(kept()) == n0, B.ev(TOAST))
    fail_next(0)
    # no launcher
    B.ev('S.srv=false; renderSealed()')
    C.ok('without the launcher the row explains instead of offering', 'Start Spellbench Web.bat' in B.ev(ROW) and not B.ev('!!document.querySelector(".setdl [data-dl]")'), B.ev(ROW))
    C.ok('no page errors', not B.errs, B.errs[:3]); C.ok('no warnings', not B.warns, B.warns[:3])
    B.close()

    # a game fetches the pictures of its decks in the background
    B = Bench(p); n0 = len(kept())
    B.start('ai'); B.pg.wait_for_timeout(3000)
    asked = kept()[n0:]; paths = {a['path'] for a in asked}
    uniq = B.ev('Object.values(S.game.db).filter(c=>c.img).length')
    C.ok('when a game starts, the pictures of both decks are asked for in the background', uniq >= 20 and len(paths) == uniq and len(asked) == uniq, (uniq, len(paths), len(asked)))
    shown = B.ev('new Set([...document.querySelectorAll("#gboard .card[data-iid]")].map(e=>S.game.cards[e.dataset.iid]&&S.game.cards[e.dataset.iid].id)).size')
    C.ok('also for cards that are still in the libraries', len(paths) > shown, (len(paths), shown))
    acts, trace = B.play(max_acts=25, secs=90)
    C.ok('and the game plays on', acts >= 15 and not any(t.startswith('STUCK') for t in trace), (acts, trace[-3:]))
    C.ok('no page errors', not B.errs, B.errs[:3]); C.ok('no warnings', not B.warns, B.warns[:3])
    B.close()
C.done()
