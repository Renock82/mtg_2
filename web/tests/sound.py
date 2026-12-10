"""Renders every table sound offline and measures it. Nobody can listen in a test, so this checks what can be
   checked: each sound is audible, none can clip however much happens at once, and none runs on too long."""
import sys
from bench import Bench, Checks, sync_playwright

JS = r'''
async (vol)=>{
  const sr=44100, out=[];
  const measure=async(build,len)=>{
    const c=new OfflineAudioContext(2,Math.floor(sr*len),sr), g=sndGraph(c); g.out.gain.value=vol; build(g);
    const buf=await c.startRendering(), L=buf.getChannelData(0), R=buf.getChannelData(1);
    let peak=0, last=0; for(let i=0;i<L.length;i++){const a=Math.max(Math.abs(L[i]),Math.abs(R[i])); if(a>peak) peak=a; if(a>0.001) last=i;}
    return {peak:+peak.toFixed(3),end:+(last/sr).toFixed(2)};
  };
  const opts={cast:{col:'R'},enter:{col:'G',n:3},spell:{col:'U'},hit:{n:3},face:{n:5},turn:{mine:true}};
  for(const k of Object.keys(SOUNDS)) out.push([k,await measure(g=>SOUNDS[k](g,.02,opts[k]||{}),3.2)]);
  for(const c of Object.keys(SCOL)) out.push(['spell:'+c,await measure(g=>SOUNDS.spell(g,.02,{col:c}),2.4)]);
  out.push(['busy combat',await measure(g=>{SOUNDS.attack(g,.02,{}); for(let i=0;i<3;i++) SOUNDS.hit(g,.3+i*.05,{n:4}); SOUNDS.face(g,.3,{n:7}); SOUNDS.die(g,.42,{}); SOUNDS.die(g,.48,{});},3)]);
  out.push(['everything at once',await measure(g=>{for(const k of Object.keys(SOUNDS)) SOUNDS[k](g,.02,opts[k]||{});},4)]);
  return out;
}'''
C = Checks('table sound, measured')
with sync_playwright() as p:
    B = Bench(p)
    for vol in (0.6, 1.0):
        res = B.pg.evaluate(JS, vol)
        print(f'    volume {vol}: ' + ', '.join(f'{n} {m["peak"]}' for n, m in res))
        for name, m in res:
            C.ok(f'vol {vol}: {name} cannot clip', m['peak'] < 0.98, m)
            if vol == 0.6:
                C.ok(f'{name} is audible', m['peak'] > 0.03, m)
                C.ok(f'{name} is short', m['end'] < (2.4 if name in ('win', 'lose', 'everything at once') else 1.4), m)
    C.ok('no page errors', not B.errs, B.errs[:3])
    B.close()
C.done()
