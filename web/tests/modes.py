"""The other ways to sit at the table: classic table, motion Simple and Off, a system that asks for less
   motion, sound off, the practice dummy, and two players on one device."""
import json, sys
from bench import Bench, Checks, HERE, sync_playwright

C = Checks('table modes and settings')
with sync_playwright() as p:
    for tag, store, kw, want in [('motion Simple', {'sb.fx': json.dumps({'motion': 'reduced'})}, {}, 'reduced'),
                                 ('motion Off', {'sb.fx': json.dumps({'motion': 'off'})}, {}, 'off'),
                                 ('system asks for less motion', {}, {'reduced': True}, 'off'),
                                 ('sound and shake off', {'sb.fx': json.dumps({'snd': False, 'shake': False})}, {}, 'full')]:
        B = Bench(p, store=store, **kw); B.start('ai')
        C.ok(f'{tag}: motion is {want}', B.ev('fxMotion()') == want)
        acts, trace = B.play(max_acts=40, secs=45)
        st = B.ev('({turn:S.game.turn,anims:document.getAnimations().length,layer:!!document.querySelector("#fxlayer")})')
        C.ok(f'{tag}: the game is played', st['turn'] >= 3 and not any(t.startswith('STUCK') for t in trace), (st, trace[-3:]))
        if want != 'full':
            C.ok(f'{tag}: no effects layer', not st['layer'])
        if want == 'off':
            C.ok(f'{tag}: nothing is animated', st['anims'] == 0, st)
        C.ok(f'{tag}: no errors', not B.errs and not B.warns, (B.errs[:2], B.warns[:2]))
        B.close()
    # classic table: sound still follows the game, nothing else changes
    B = Bench(p, store={'sb.table': '"classic"'}); B.start('ai')
    for i in range(14):
        B.ev('(()=>{const b=document.querySelector(".ctl-btns .btn.pri:not(:disabled)"); if(b) b.click();})()'); B.pg.wait_for_timeout(330)
    C.ok('classic table: no whole-screen layout', not B.ev('document.body.classList.contains("in-match")') and B.ev('document.querySelector("#gboard").className') == 'g-board')
    C.ok('classic table: the game is followed (for sound)', sum(B.ev('__T.counts').values()) > 0, B.ev('__T.counts'))
    C.ok('classic table: no errors', not B.errs and not B.warns, (B.errs[:2], B.warns[:2])); B.close()
    for tag, mode in [('practice dummy', 'solo'), ('two players on one device', 'hotseat')]:
        B = Bench(p); pg = B.pg
        B.ev("(async()=>{const a=await exampleDeck('ia-green'), b=await exampleDeck('ia-black'); S.setup=Object.assign(S.setup||{},{mode:'%s',p1:a.id,p2:b.id,format:'freeform',first:'p1'}); save('sb.setup',S.setup); location.hash='#play'; await new Promise(r=>setTimeout(r,300)); await beginGame(true);})()" % mode)
        pg.wait_for_function('!!(S.game&&document.querySelector("#game"))', timeout=60000)
        pg.add_script_tag(path=str(HERE / 'driver.js')); pg.wait_for_timeout(2300)
        acts, trace = B.play(max_acts=70, secs=50, takeover=(mode == 'hotseat'))
        st = B.ev('({turn:S.game.turn,counts:__T.counts})')
        C.ok(f'{tag}: the game is played', st['turn'] >= 3 and not any(t.startswith('STUCK') for t in trace), (st['turn'], trace[-3:]))
        C.ok(f'{tag}: no errors', not B.errs and not B.warns, (B.errs[:2], B.warns[:2])); B.close()
C.done()
