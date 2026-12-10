"""Requests to Scryfall keep to its limits (scryfall.com/docs/api/rate-limits: searches, lookups by name and card
   collections 2 a second, everything else 10 a second), and when Scryfall asks for a pause (429) Spellbench waits
   and then carries on by itself. Scryfall is stood in for, so this checks Spellbench's side only."""
import time
from bench import Bench, Checks, sync_playwright

C = Checks('polite to Scryfall')
with sync_playwright() as p:
    B = Bench(p); pg = B.pg
    refuse = {'n': 0}

    def named(route):
        if refuse['n'] > 0:
            refuse['n'] -= 1
            return route.fulfill(status=429, content_type='application/json', body='{"object":"error","status":429,"code":"rate_limited","details":"Too many requests."}')
        return route.fallback()

    pg.route('**/api.scryfall.com/cards/named**', named)
    pg.wait_for_timeout(1300)                                     # let the requests of the start finish
    # note the moment each request leaves the page
    B.ev("""(()=>{window.__sent=[]; const f=window.fetch; window.fetch=function(u){ if(String(u).includes('api.scryfall.com')) __sent.push([performance.now(),String(u)]); return f.apply(this,arguments); };})()""")
    B.ev("""Promise.all([sf('/cards/search?q=a',{allow404:true}),sf('/sets'),sf('/cards/search?q=b',{allow404:true}),sf('/sets'),
        sf('/cards/collection',{method:'POST',body:JSON.stringify({identifiers:[{name:'Giant Growth'}]})}),sf('/sets'),sf('/sets'),
        sf('/cards/named?fuzzy=Giant%20Growth',{allow404:true})]).then(()=>true)""")
    sent = B.ev('__sent')
    slow = [t for t, u in sent if any(k in u for k in ('/cards/search', '/cards/collection', '/cards/named'))]
    every = [t for t, u in sent]
    gs = [round(b - a) for a, b in zip(slow, slow[1:])]
    ga = [round(b - a) for a, b in zip(every, every[1:])]
    C.ok('eight requests asked for at once all go out', len(sent) == 8 and len(slow) == 4, len(sent))
    C.ok('searches, name lookups and collections leave at most two a second', bool(gs) and min(gs) >= 500, gs)
    C.ok('any two requests are at least a tenth of a second apart', bool(ga) and min(ga) >= 100, ga)

    # Scryfall answers "too many requests" once: wait, say so, try again, succeed
    B.ev('sfPauseMs=1500; window.__r=undefined')
    refuse['n'] = 1; t0 = time.time()
    B.ev("sf('/cards/named?fuzzy=Giant%20Growth',{allow404:true}).then(j=>{window.__r=j?j.name:'none';},e=>{window.__r='ERR '+e.message;}); 0")
    pg.wait_for_timeout(900)
    note = B.ev('(()=>{const n=document.getElementById("net"); return {shown:!n.hidden,text:n.textContent};})()')
    C.ok('asked for a pause: Spellbench says so and waits', note['shown'] and 'asked for a pause' in note['text'] and B.ev('window.__r') is None, note)
    pg.wait_for_function('window.__r!==undefined', timeout=15000); took = time.time() - t0
    C.ok('then carries on by itself and gets the card', B.ev('window.__r') == 'Giant Growth' and took >= 2.4, (B.ev('window.__r'), round(took, 1)))
    C.ok('and the note goes away', B.ev('document.getElementById("net").hidden'))

    # asked twice in a row: stop and tell the player, instead of hammering on
    B.ev('window.__r=undefined'); refuse['n'] = 2
    B.ev("sf('/cards/named?fuzzy=Giant%20Growth',{allow404:true}).then(j=>{window.__r=j?j.name:'none';},e=>{window.__r='ERR '+e.message;}); 0")
    pg.wait_for_function('window.__r!==undefined', timeout=15000)
    C.ok('asked again straight after: gives up with a clear message', 'still asking for a pause' in (B.ev('window.__r') or ''), B.ev('window.__r'))
    C.ok('exactly two tries were made', refuse['n'] == 0)
    C.ok('and the note says to wait', 'still asking for a pause' in B.ev('document.getElementById("net").textContent') and not B.ev('document.getElementById("net").hidden'))

    # a real action: adding an example deck asks for its cards in batches and the tile names the artist
    B.ev('sfPauseMs=30000; __sent.length=0')
    pg.click('[data-exadd="ia-green"]'); pg.wait_for_function('S.decks.length>0', timeout=20000); pg.wait_for_timeout(500)
    credit = B.ev('[...document.querySelectorAll(".dtile .art-by")].map(e=>e.textContent)')
    C.ok('a deck tile names the artist of its picture', len(credit) == 1 and credit[0].startswith('Art: ') and len(credit[0]) > 6, credit)
    C.ok('cards remember their artist', B.ev('S.decks[0].main.every(e=>typeof e.c.artist==="string"&&e.c.artist.length>0)'))
    C.ok('no page errors', not B.errs, B.errs[:3]); C.ok('no warnings', not B.warns, B.warns[:3])
    B.close()
C.done()
