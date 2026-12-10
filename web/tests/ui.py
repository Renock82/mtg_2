"""The screens that came with versioning and the table pass: the update note, Versions, the version shown at the
   top left, opening and pinning an earlier version, Sound and effects, the menus, full screen, and the site bar
   stepping aside and coming back."""
import json, os, shutil, sys
from bench import Bench, Checks, WEB, BASE, sync_playwright

C = Checks('versions, settings and menus')
with sync_playwright() as p:
    B = Bench(p, store={'spellbench.ver': None}, keep_note=True); pg = B.pg; pg.wait_for_timeout(2600)
    ver = B.ev('APP.version')
    C.ok('first run of a version: the update note shows', B.ev('!!document.getElementById("vernote")'))
    C.ok('the version is remembered', B.ev('localStorage.getItem("spellbench.ver")') == ver)
    VJ = json.load(open(WEB / 'versions.json', encoding='utf-8'))
    C.ok('versions.json calls this version the latest, and every version it lists is in the folder', VJ['latest'] == ver and VJ['versions'][0]['v'] == ver and all((WEB / v['file']).exists() for v in VJ['versions']), VJ)
    lab = B.ev('(()=>{const e=document.getElementById("brandver"), r=e.getBoundingClientRect(); return {t:e.textContent,x:Math.round(r.left),y:Math.round(r.top),w:Math.round(r.width),old:e.classList.contains("old")};})()')
    C.ok('the version in use is shown at the top left, beside the name', lab['t'] == 'v' + ver and lab['w'] > 10 and lab['x'] < 320 and lab['y'] < 50 and not lab['old'], lab)
    news = B.ev('[...document.querySelectorAll("#vernote .vnlist b")].map(b=>b.textContent)')
    C.ok('no record of an earlier run (coming from 1.0.0): the note lists every version since', news[:1] == [ver] and '1.1.0' in news and '1.0.0' not in news, news)
    C.ok('a backup was made first (through the launcher)', 'backed up' in (B.ev('(document.querySelector("[data-vnbk]")||{}).textContent') or ''))
    pg.click('[data-vn="new"]'); pg.wait_for_timeout(600)
    rows = B.ev('[...document.querySelectorAll(".verrow")].map(r=>r.innerText.replace(/\\n/g," | "))')
    C.ok('Versions lists this version and an earlier one', len(rows) >= 2 and ver in rows[0], rows)
    opened = B.ev('[...document.querySelectorAll(".verbefore details")].map(d=>[d.querySelector(".label").textContent.replace("New in ","").trim(), d.open])')
    C.ok('and opens the news of the versions not seen yet', ['1.1.0', True] in opened and ['1.0.0', False] in opened, opened)
    sh = B.ev('(()=>{const s=document.getElementById("sheet"), r=s.getBoundingClientRect(); return {top:r.top,bottom:r.bottom,h:innerHeight,scrolls:s.scrollHeight>s.clientHeight,oy:getComputedStyle(s).overflowY};})()')
    C.ok('a long list stays inside the window and scrolls', sh['top'] >= 0 and sh['bottom'] <= sh['h'] and (not sh['scrolls'] or sh['oy'] in ('auto', 'scroll')), sh)
    older = B.ev('(document.querySelector("[data-verpin]")||{dataset:{}}).dataset.verpin')
    C.ok('an earlier version can be pinned', bool(older), older)
    if older:
        pg.click(f'[data-verpin="{older}"]'); pg.wait_for_timeout(500)
        C.ok('pin stored', B.ev('localStorage.getItem("spellbench.pin")') == older)
        pg.click('[data-modal-close]'); pg.reload(); pg.wait_for_timeout(1800)
        C.ok('next start: the notice about the pinned version', B.ev('!!document.getElementById("verpin")'))
        try:
            pg.wait_for_url(f'**/spellbench-web-{older}.html', timeout=9000); went = True
        except Exception:
            went = False
        C.ok('then the earlier version opens', went, pg.url)
        pg.wait_for_timeout(1200)
        C.ok('the earlier version runs on the same data without errors', not B.errs, B.errs[:3])
        pg.goto(BASE + 'spellbench.html?latest#decks'); pg.wait_for_timeout(1500)
        C.ok('?latest opens the newest once, without the notice', B.ev('typeof APP!=="undefined"&&APP.version') == ver and not B.ev('!!document.getElementById("verpin")'))
        B.ev('openVersions()'); pg.wait_for_timeout(600); pg.click('[data-verpin=""]'); pg.wait_for_timeout(400)
        C.ok('unpinned', B.ev('localStorage.getItem("spellbench.pin")') is None); pg.click('[data-modal-close]')
    B.ev('openFxSettings()'); pg.wait_for_timeout(400)
    pg.click('[data-fxmo="reduced"]'); pg.click('[data-fxset="shake"]'); pg.wait_for_timeout(200)
    C.ok('settings are saved', B.ev('fxMotion()') == 'reduced' and B.ev('fxs().shake') is False)
    pg.click('[data-fxmo="full"]'); pg.click('[data-fxset="shake"]'); pg.click('[data-modal-close]')
    pg.click('#brandbtn'); pg.wait_for_timeout(250)
    items = B.ev('[...document.querySelectorAll("#menu button")].map(b=>b.textContent)')
    C.ok('the Spellbench menu has Sound and effects, and Versions', any('Sound and effects' in x for x in items) and any('Versions' in x for x in items), items)
    pg.keyboard.press('Escape')
    B.start('ai')
    C.ok('during a match the site bar steps aside', B.ev('document.body.classList.contains("in-match")') and B.ev('getComputedStyle(document.querySelector(".top")).display') == 'none')
    rows = B.ev('[".ar-opp-top",".ar-field.opp",".ar-mid",".ar-field.me",".ar-bottom"].map(s=>Math.round(document.querySelector(s).getBoundingClientRect().height))')
    C.ok('the two battlefields share the height', rows[1] == rows[3] and rows[1] > rows[0] and sum(rows) <= 901, rows)
    tip = B.ev('(document.querySelector(".ar-ladder .st[data-stop]")||{}).title')
    C.ok('step chips explain themselves', bool(tip) and ':' in tip and 'click to change' in tip, tip)
    C.ok('cards are sized to the window', 100 <= int(B.ev('parseInt(document.querySelector("#gboard").style.getPropertyValue("--cwb"))')) <= 172)
    st = B.ev('(()=>{const e=document.querySelector(".ar-menu .ar-ver"); if(!e||!e.getClientRects().length) return null; const r=e.getBoundingClientRect(), b=e.parentNode.getBoundingClientRect(), p=document.querySelector(".ar-tl").children[1].getBoundingClientRect(), row=document.querySelector(".ar-opp-top").getBoundingClientRect(); return {t:e.textContent,left:Math.round(r.left),top:Math.round(r.top),right:Math.round(r.right),bottom:Math.round(r.bottom),logoBottom:Math.round(b.bottom),portraitLeft:Math.round(p.left),rowBottom:Math.round(row.bottom)};})()')
    C.ok('at the table the version sits under the logo, clear of the portrait and inside the top row', bool(st) and st['t'] == 'v' + ver and st['left'] >= 0 and st['top'] >= st['logoBottom'] and st['right'] <= st['portraitLeft'] and st['bottom'] <= st['rowBottom'] and st['top'] < 120, st)
    # the hover preview: beside the hand for a hand card, beside the pointer elsewhere
    B.ev("(()=>{const G=S.game; act(G,{t:'keep'}); S.hist=[]; renderTable(true);})()"); pg.wait_for_timeout(300)
    # the middle card of the fan: it hardly tilts, so a point near its top-left is really on it
    r = B.ev('(()=>{const c=[...document.querySelectorAll(".ar-hand .gcard")], e=c[Math.floor((c.length-1)/2)]; const r=e.getBoundingClientRect(); return [r.left+r.width*.14,Math.min(innerHeight-8,r.top+34)];})()')
    pg.mouse.move(r[0], r[1] - 160); pg.mouse.move(r[0], r[1] - 3); pg.mouse.move(r[0], r[1]); pg.wait_for_timeout(600)
    f = B.ev('(()=>{const f=document.getElementById("float"), h=document.querySelector(".ar-hand .gcard").getBoundingClientRect(); const r=f.getBoundingClientRect(); return {shown:!f.hidden,right:r.right,left:r.left,handLeft:h.left};})()')
    C.ok('pointing at a hand card shows its preview beside the hand, not over it', f['shown'] and f['right'] <= f['handLeft'] + 1 and f['left'] >= 8, f)
    # a card that leaves from under a resting pointer takes its preview with it
    B.ev("(()=>{const G=S.game, i=S.hov.iid; act(G,{t:'fx',k:'move',iid:i,to:'library',pos:'bottom',src:i}); G.fxWin=null; afterAct();})()"); pg.wait_for_timeout(300)
    gone = B.ev('(()=>{const f=document.getElementById("float"); const el=document.elementFromPoint(%f,%f), c=el&&el.closest("[data-iid]"); return f.hidden||(!!c&&!!S.hov&&c.dataset.iid===S.hov.iid);})()' % (r[0], r[1]))
    C.ok('a card that leaves from under the pointer takes its preview with it', gone)
    pg.mouse.move(12, 300); pg.wait_for_timeout(250)
    C.ok('and the preview goes away with the pointer', B.ev('document.getElementById("float").hidden'))
    pg.click('.ar-menu'); pg.wait_for_timeout(250)
    items = B.ev('[...document.querySelectorAll("#menu button")].map(b=>b.textContent)')
    C.ok('the logo on the table opens the menu, with the other screens in it', 'Decks' in items and 'Collection' in items, items)
    pg.keyboard.press('Escape')
    pg.click('[data-g="snd"]'); off = B.ev('fxs().snd'); pg.click('[data-g="snd"]'); on = B.ev('fxs().snd')
    C.ok('the speaker button switches table sound', off is False and on is True)
    pg.keyboard.press('f'); pg.wait_for_timeout(600); fs1 = B.ev('!!document.fullscreenElement'); pg.keyboard.press('f'); pg.wait_for_timeout(600); fs2 = B.ev('!!document.fullscreenElement')
    C.ok('F goes full screen and back', fs1 and not fs2, (fs1, fs2))
    pg.click('.ar-menu'); pg.wait_for_timeout(200); pg.click('#menu button:has-text("Decks")'); pg.wait_for_timeout(500)
    C.ok('leaving the table brings the site bar back', B.ev('route()') == 'decks' and not B.ev('document.body.classList.contains("in-match")'))
    pg.click('nav a[data-r="play"]'); pg.wait_for_timeout(600)
    B.ev('fxSet({imm:false}); renderTable(true)'); pg.wait_for_timeout(400)
    C.ok('whole-screen layout off: the 1.0 table', not B.ev('document.body.classList.contains("in-match")') and 'imm' not in B.ev('document.querySelector("#gboard").className'))
    B.ev('fxSet({imm:true}); renderTable(true)')
    pg.set_viewport_size({'width': 900, 'height': 620}); pg.wait_for_timeout(500)
    C.ok('a small window keeps the 1.0 layout', 'imm' not in B.ev('document.querySelector("#gboard").className'))
    C.ok('and shows the version in the site bar, not on the table', B.ev('document.getElementById("brandver").getClientRects().length') > 0 and B.ev('document.querySelector(".ar-ver").getClientRects().length') == 0)
    C.ok('no page errors', not B.errs, B.errs[:3]); C.ok('no warnings', not B.warns, B.warns[:3])
    B.close()
    # coming from the version before: the note has only the newest line
    B = Bench(p, store={'spellbench.ver': VJ['versions'][1]['v']}, keep_note=True); B.pg.wait_for_timeout(800)
    note = B.ev('(()=>{const n=document.getElementById("vernote"); return n?{list:!!n.querySelector(".vnlist"),text:n.innerText}:null;})()')
    C.ok('coming from the version before: the note has only what is new since', bool(note) and not note['list'] and B.ev('CHANGES[0].sum') in note['text'], note)
    B.pg.reload(); B.pg.wait_for_timeout(1500)
    C.ok('the same version again: no note', not B.ev('!!document.getElementById("vernote")'))
    B.close()
    # every earlier version in the folder opens on its own and runs
    for v in VJ['versions'][1:]:
        B = Bench(p, page=v['file']); B.pg.wait_for_timeout(600)
        got = B.ev('typeof APP==="undefined"?null:[APP.version,APP.archived]')
        C.ok(f"version {v['v']} opens from {v['file']} without errors", not B.errs and got in (None, [v['v'], True]) and B.ev('!!document.querySelector("#brandbtn")'), (got, B.errs[:3]))
        B.close()
    # a copy of this version under its archive name behaves as an earlier version
    arch = WEB / f'spellbench-web-{ver}.html'
    made = not arch.exists()
    if made:
        shutil.copy(WEB / 'spellbench.html', arch)
    try:
        B = Bench(p, page=arch.name); pg = B.pg; pg.wait_for_timeout(600)
        C.ok('an archived copy knows it is one', B.ev('APP.archived') is True)
        lab = B.ev('(()=>{const e=document.getElementById("brandver"); return {t:e.textContent,old:e.classList.contains("old")};})()')
        C.ok('and says so beside its version number', lab['t'].startswith('v' + ver) and 'earlier version' in lab['t'] and lab['old'], lab)
        pg.click('#brandbtn'); pg.wait_for_timeout(250)
        C.ok('and offers the way back to the newest', 'Open the newest version' in B.ev('[...document.querySelectorAll("#menu button")].map(b=>b.textContent)'))
        C.ok('no page errors (archived copy)', not B.errs, B.errs[:3]); B.close()
    finally:
        if made:
            os.remove(arch)
C.done()
