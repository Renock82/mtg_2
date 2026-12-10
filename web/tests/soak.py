"""Computer against computer with effects on: whole games at watch speeds 8, 2 and 1.
   Usage: soak.py [seconds per speed, default 60]"""
import json, sys, time
from bench import Bench, Checks, sync_playwright

SECS = int(sys.argv[1]) if len(sys.argv) > 1 else 60
C = Checks('computer against computer')
with sync_playwright() as p:
    for speed in (8, 2, 1):
        B = Bench(p); B.start('watch', speed=speed)
        t0 = time.time(); games = 0; last = None; same = 0; kids = part = 0; st = {}
        # at 8x a whole game must come to its end; a long one may run past the window (up to two and a half windows)
        while time.time() - t0 < SECS or (speed == 8 and games == 0 and time.time() - t0 < SECS * 2.5):
            st = B.ev('(()=>{const G=wLive(), L=document.querySelector("#fxlayer"); return {turn:G.turn,step:G.step,over:!!G.over,n:S.W?S.W.tl.length:0,kids:L?L.children.length:0,part:PT.p.length}})()')
            kids = max(kids, st['kids']); part = max(part, st['part'])
            if st['over']:
                games += 1; B.pg.wait_for_timeout(1900)
                B.ev("(async()=>{closeModal(); S.overShown=false; await beginGame(false); if(S.W){S.W.speed=%s; S.W.paused=false; scheduleAI();}})()" % speed); B.pg.wait_for_timeout(1200); continue
            key = (st['turn'], st['step'], st['n']); same = same + 1 if key == last else 0; last = key
            if same > 40:
                break
            B.pg.wait_for_timeout(500)
        print(f'    {speed}x: {games} games finished, now turn {st.get("turn")}; most effect elements {kids}, most sparks {part}; {json.dumps(B.ev("__T.counts"))}')
        C.ok(f'{speed}x: the game keeps moving', same <= 40, st)
        if speed == 8:
            C.ok('8x: at least one whole game', games >= 1)
            C.ok('8x: only the essentials are drawn', kids <= 3 and part == 0, (kids, part))
        C.ok(f'{speed}x: effects stay bounded', kids < 60 and part <= 700, (kids, part))
        C.ok(f'{speed}x: no page errors', not B.errs, B.errs[:3])
        C.ok(f'{speed}x: no warnings', not [w for w in B.warns if 'effects' in w.lower()], B.warns[:3])
        B.close()
C.done()
