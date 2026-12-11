"""Card pictures and the card back, with Scryfall stood in for as it is in late 2026 and as it will be from
   1 January 2027, when most JPEG versions stop and WebP ones under new names take over. Also: a card back of the
   player's own, and no card back at all. The pictures here are plain rectangles made by the bench."""
import json, re, shutil, tempfile, urllib.request
from pathlib import Path
from bench import Bench, Checks, WEB, BASE, ERA, PIC_SEEN, PNG, sync_playwright

C = Checks('card pictures and the card back')

# put a picture on the page through the app's own code, let its fallback chain run, and report what ended up showing
HELPER = """window.__pic=(html)=>new Promise(res=>{
  const d=document.createElement('div'); d.className='card'; d.style.cssText='position:fixed;left:0;top:0;width:63px;height:88px;z-index:99999';
  d.innerHTML=html; document.body.append(d); const im=d.querySelector('img'); if(!im){d.remove(); return res({ok:false,gone:true});}
  const t0=Date.now(), t=setInterval(()=>{
    if(!im.isConnected){clearInterval(t); d.remove(); res({ok:false,gone:true});}
    else if(im.complete&&im.naturalWidth>0){clearInterval(t); const src=im.currentSrc||im.src; d.remove(); res({ok:true,src});}
    else if(Date.now()-t0>8000){clearInterval(t); d.remove(); res({ok:false,timeout:true,src:im.src});}
  },40); });"""
CARD = 'S.decks[0].main.map(e=>e.c).find(c=>c.art&&!/Land/.test(c.type))'
TILE = '(()=>{const im=document.querySelector(".dtile .art img"); return im&&im.complete&&im.naturalWidth>0?(im.currentSrc||im.src):null;})()'
kind = lambda u: re.search(r'scryfall\.io/([a-z_]+)/.*\.(jpg|webp|png)', u or '').groups() if re.search(r'scryfall\.io/([a-z_]+)/.*\.(jpg|webp|png)', u or '') else None


def add_deck(B, which='ia-green'):
    n = B.ev('S.decks.length')
    B.pg.click(f'[data-exadd="{which}"]'); B.pg.wait_for_function(f'S.decks.length>{n}', timeout=20000); B.pg.wait_for_timeout(300)


def asked_to_keep():
    return json.loads(urllib.request.urlopen(BASE + 'api/_bench/cache', timeout=3).read())


with sync_playwright() as p:
    # ---- late 2026: Scryfall offers the old and the new names side by side ----
    ERA.update(keys='both', pics='2026', back=True); PIC_SEEN.clear()
    B = Bench(p); pg = B.pg; B.ev(HELPER)
    pg.wait_for_function('document.documentElement.classList.contains("has-cardback")', timeout=8000)
    cb = B.ev('({how:document.documentElement.dataset.cardback,v:document.documentElement.style.getPropertyValue("--cardback")})')
    C.ok('no card back of your own: the Magic card back comes from Scryfall', cb['how'] == 'scryfall' and 'https://backs.scryfall.io/normal/0/a/0aeebaf5-8c7d-4636-9e82-8c27447861f7.jpg' in cb['v'], cb)
    bg = B.ev('(()=>{const d=document.createElement("div"); d.className="card"; d.innerHTML="<div class=\\"back\\"></div>"; document.body.append(d); const v=getComputedStyle(d.firstChild).backgroundImage; d.remove(); return v;})()')
    C.ok('face-down cards are drawn with it', 'backs.scryfall.io' in bg, bg[:80])
    own_first = [u for u, _ in PIC_SEEN if 'backs.scryfall.io' in u]
    C.ok('it is asked for once', len(own_first) == 1, own_first)
    add_deck(B)
    card = B.ev(f'(()=>{{const c={CARD}; return {{img:c.img,art:c.art}};}})()')
    C.ok('a card added now keeps the JPEG as its everyday picture and the art crop under its new name', kind(card['img']) == ('normal', 'jpg') and kind(card['art']) == ('art', 'webp'), card)
    pg.wait_for_function(TILE + '!==null', timeout=8000)
    C.ok('the deck tile shows the art crop in the new format', kind(B.ev(TILE)) == ('art', 'webp'), B.ev(TILE))
    big = B.ev(f'__pic(bigFace({CARD},0))'); small = B.ev(f'__pic(face({CARD},0,true))')
    C.ok('the zoom picture is the new "display" version', big['ok'] and kind(big['src']) == ('display', 'webp'), big)
    C.ok('the everyday picture is the JPEG that stays', small['ok'] and kind(small['src']) == ('normal', 'jpg'), small)
    pg.wait_for_timeout(900)
    kept = asked_to_keep(); paths = [k['path'] for k in kept]
    C.ok('the launcher is asked to keep each picture under its own kind', any(re.match(r'cache/ice/art/.+\.webp$', x) for x in paths) and any(re.match(r'cache/ice/large/.+\.webp$', x) for x in paths)
         and any(re.match(r'cache/ice/normal/.+\.jpg$', x) for x in paths), paths[:6])
    C.ok('and the file kind matches the address', bool(kept) and all(k['url'].split('?')[0].rsplit('.', 1)[1] == k['path'].rsplit('.', 1)[1] for k in kept), kept[:3])
    leaving = [u for u, _ in PIC_SEEN if kind(u) and kind(u)[0] in ('small', 'large', 'art_crop', 'border_crop')]
    C.ok('nothing is asked for under a name that ends with 2026', not leaving, leaving[:3])
    C.ok('no page errors', not B.errs, B.errs[:3]); C.ok('no warnings', not B.warns, B.warns[:3])
    B.close()

    # ---- a deck saved earlier: its cards carry only the old addresses ----
    ERA.update(keys='old', pics='2026'); PIC_SEEN.clear()
    B = Bench(p); add_deck(B)
    saved = B.ev('localStorage.getItem("sb.decks")')
    C.ok('a deck saved before carries the old addresses', kind(B.ev(f'{CARD}.art')) == ('art_crop', 'jpg') and kind(B.ev(f'{CARD}.img')) == ('normal', 'jpg'))
    B.close()

    # ---- if the new addresses were not what we expect, 2026 still works through the old ones ----
    ERA.update(keys='old', pics='old-only'); PIC_SEEN.clear()
    B = Bench(p, store={'sb.decks': saved}); pg = B.pg; B.ev(HELPER)
    pg.wait_for_function(TILE + '!==null', timeout=8000)
    big = B.ev(f'__pic(bigFace({CARD},0))')
    C.ok('new address missing: the tile falls back to the old art crop', kind(B.ev(TILE)) == ('art_crop', 'jpg'), B.ev(TILE))
    C.ok('new address missing: the zoom falls back to the old large picture', big['ok'] and kind(big['src']) == ('large', 'jpg'), big)
    B.close()

    # ---- 1 January 2027: small, large, art_crop and border_crop are gone ----
    ERA.update(keys='new', pics='2027'); PIC_SEEN.clear()
    B = Bench(p, store={'sb.decks': saved}); pg = B.pg; B.ev(HELPER)
    pg.wait_for_function(TILE + '!==null', timeout=8000)
    big = B.ev(f'__pic(bigFace({CARD},0))'); small = B.ev(f'__pic(face({CARD},0,true))')
    C.ok('2027, a deck saved in 2026: its tile still shows art', kind(B.ev(TILE)) == ('art', 'webp'), B.ev(TILE))
    C.ok('2027: its zoom picture still arrives, as "display"', big['ok'] and kind(big['src']) == ('display', 'webp'), big)
    C.ok('2027: its everyday picture is unchanged', small['ok'] and kind(small['src']) == ('normal', 'jpg'), small)
    refused = [u for u, st in PIC_SEEN if st != 200]
    C.ok('2027: no address that is gone was even asked for', not refused, refused[:3])
    add_deck(B, 'ia-black')
    NEW = 'S.decks.find(d=>/Necro/i.test(d.name)).main.map(e=>e.c).find(c=>!/Land/.test(c.type))'
    fresh = B.ev(f'(()=>{{const c={NEW}; return {{img:c.img,art:c.art}};}})()')
    C.ok('2027: a card added then has its pictures (from the new names)', kind(fresh['img']) == ('normal', 'jpg') and kind(fresh['art']) == ('art', 'webp'), fresh)
    one = B.ev(f'__pic(face({NEW},0,true))')
    C.ok('2027: and it shows', one['ok'], one)
    C.ok('no page errors', not B.errs, B.errs[:3]); C.ok('no warnings', not B.warns, B.warns[:3])
    B.close()

    # ---- harder than announced: the everyday JPEG is gone from its old address too ----
    ERA.update(keys='new', pics='2027-strict'); PIC_SEEN.clear()
    B = Bench(p, store={'sb.decks': saved}); pg = B.pg; B.ev(HELPER)
    small = B.ev(f'__pic(face({CARD},0,true))'); big = B.ev(f'__pic(bigFace({CARD},0))')
    C.ok('even without the old everyday JPEG a saved card shows, as the WebP "grid"', small['ok'] and kind(small['src']) == ('grid', 'webp'), small)
    C.ok('and its zoom picture too', big['ok'] and kind(big['src']) == ('display', 'webp'), big)
    B.close()

    # ---- a card back of your own comes first ----
    ERA.update(keys='both', pics='2026', back=True); PIC_SEEN.clear()
    tmp = Path(tempfile.mkdtemp(prefix='spellbench-back-'))
    try:
        for f in ('spellbench.html', 'versions.json'):
            shutil.copy(WEB / f, tmp / f)
        (tmp / 'cardback.png').write_bytes(PNG)
        B = Bench(p, root=tmp); pg = B.pg
        pg.wait_for_function('document.documentElement.classList.contains("has-cardback")', timeout=8000)
        cb = B.ev('({how:document.documentElement.dataset.cardback,v:document.documentElement.style.getPropertyValue("--cardback")})')
        C.ok('a cardback.png of your own next to Spellbench is used', cb['how'] == 'own' and 'cardback.png' in cb['v'] and 'scryfall' not in cb['v'], cb)
        C.ok('and Scryfall is not asked for a card back then', not [u for u, _ in PIC_SEEN if 'backs.scryfall.io' in u])
        B.close()
    finally:
        shutil.rmtree(tmp, ignore_errors=True)

    # ---- no card back to be had: the drawn one stays ----
    for what, era in (('the card back host answers "not found"', dict(pics='2026', back=False)), ('there is no internet', dict(pics=None))):
        ERA.update(keys='old', back=True); ERA.update(era); PIC_SEEN.clear()
        B = Bench(p); B.pg.wait_for_timeout(1500)
        bg = B.ev('(()=>{const d=document.createElement("div"); d.className="card"; d.innerHTML="<div class=\\"back\\"></div>"; document.body.append(d); const v=getComputedStyle(d.firstChild).backgroundImage; d.remove(); return v;})()')
        C.ok(f'{what}: the drawn back stays', not B.ev('document.documentElement.classList.contains("has-cardback")') and 'url(' not in bg and 'gradient' in bg, bg[:60])
        C.ok(f'{what}: no page errors', not B.errs, B.errs[:3])
        B.close()
C.done()
