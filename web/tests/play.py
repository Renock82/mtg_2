"""A whole game against the computer, played from the human seat through the real buttons and cards, effects on.
   Usage: play.py [shots_dir]   (with a folder, frames of the main effects are saved there)"""
import json, os, sys
from bench import Bench, Checks, sync_playwright

SHOTS = sys.argv[1] if len(sys.argv) > 1 else None
WANT = [('cast', 300), ('enter', 330), ('attack', 260), ('dmg', 250), ('die', 520), ('turn', 420), ('spell', 380), ('block', 400), ('over', 900)]
C = Checks('a whole game from the human seat')
with sync_playwright() as p:
    B = Bench(p); B.start('ai')
    if SHOTS:
        os.makedirs(SHOTS, exist_ok=True)
        got = set()
        B.ev(f"__T.freezeOn={json.dumps([k for k, _ in WANT])}; __T.freezeAt=0")
        # play in short bursts so frozen frames can be photographed
        acts = 0; trace = []
        for _ in range(400):
            fz = B.ev('__T.frozen')
            if fz:
                for k, at in WANT:
                    if k in fz.replace('*', '').split(',') and k not in got:
                        B.ev(f"document.getAnimations().forEach(a=>{{try{{a.currentTime={at};}}catch(e){{}}}})")
                        B.shot(os.path.join(SHOTS, f'fx-{k}.png'), 120); got.add(k)
                B.ev('__resume()'); B.ev(f"__T.freezeOn={json.dumps([k for k, _ in WANT if k not in got])}")
            a, t = B.play(max_acts=3, secs=6); acts += a; trace += t
            if B.ev('!!(S.game&&S.game.over)') or (t and t[-1].startswith('STUCK')):
                break
    else:
        acts, trace = B.play(max_acts=700, secs=420)
    st = B.ev('({turn:S.game.turn,over:S.game.over&&S.game.over.text,life:S.game.players.map(P=>P.life),counts:__T.counts})')
    print('   ', acts, 'actions;', json.dumps(st))
    ended = bool(st['over'])
    C.ok('the game was played to its end, or for 20 turns', ended or st['turn'] >= 20, trace[-6:])
    C.ok('never stuck', not any(t.startswith('STUCK') for t in trace), trace[-6:])
    for k in ('turn', 'draw', 'land', 'cast', 'enter', 'attack', 'dmg', 'life') + (('over',) if ended else ()):
        C.ok(f'effects saw: {k}', st['counts'].get(k, 0) > 0)
    if ended:
        B.pg.wait_for_timeout(2500)
        C.ok('the result screen opened', B.ev('!document.querySelector("#modal").hidden'))
    C.ok('no page errors', not B.errs, B.errs[:3])
    C.ok('no warnings from the effects', not [w for w in B.warns if 'effects' in w.lower()], B.warns[:3])
    B.close()
C.done()
