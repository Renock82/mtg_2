"""Every kind of change the effects layer knows about, forced through the referee's by-hand tools in a
   two-player game: each must be recognised, and playing it out must raise nothing."""
import sys
from bench import Bench, Checks, HERE, sync_playwright

C = Checks('every effect, forced')
with sync_playwright() as p:
    B = Bench(p); pg = B.pg
    B.ev("(async()=>{const a=await exampleDeck('ia-green'), b=await exampleDeck('ia-black'); S.setup=Object.assign(S.setup||{},{mode:'hotseat',p1:a.id,p2:b.id,format:'freeform',first:'p1',ref:'relaxed'}); save('sb.setup',S.setup); location.hash='#play'; await new Promise(r=>setTimeout(r,300)); await beginGame(true);})()")
    pg.wait_for_function('!!(S.game&&document.querySelector("#game"))', timeout=60000)
    pg.add_script_tag(path=str(HERE / 'driver.js')); pg.wait_for_timeout(2300)
    B.ev("""(()=>{ __T.exc=[]; fxSafe=function(f,d){try{return f();}catch(e){__T.exc.push(String(e&&e.stack||e).slice(0,400)); return d;}};
      const G=S.game; act(G,{t:'keep'}); G.viewer=1; act(G,{t:'keep'}); G.viewer=0; S.hist=[]; save('sb.fullctl',true); renderTable(true); })()""")
    pg.wait_for_timeout(500)
    PRE = '(()=>{const G=S.game, me=0, op=1, P=G.players; G.prompt=null; G.fxWin=null; G.stack=[]; G.active=me; G.step="main1"; G.prio=me; G.passedBy=null; const isC=c=>/Creature/.test(c.type); const cr=p=>P[p].zones.battlefield.filter(i=>isCreatureK(G,G.cards[i])); const lib=(p,f)=>P[p].zones.library.find(i=>f(G.db[G.cards[i].id])); const put=p=>{const i=lib(p,c=>isC(c)&&parseInt(c.pt.split("/")[1])>=2); act(G,{t:"fx",k:"move",iid:i,to:"battlefield",ctl:p}); return i;}; const fxdo=a=>{const r=act(G,Object.assign({t:"fx"},a)); if(!r.ok) throw new Error(r.why);}; __T.last=[]; '

    def step(name, js, want):
        got = B.ev(PRE + js + '; afterAct(); return __T.last; })()')
        pg.wait_for_timeout(650)
        C.ok(name, all(w in got for w in want), f'wanted {want}, saw {got}')

    step('permanents arrive from the library', 'put(me); put(me); put(op); put(op)', ['enter'])
    step('exile', 'fxdo({k:"move",iid:cr(me)[0],to:"exile"})', ['exile'])
    step('back to its owner\'s hand', 'fxdo({k:"move",iid:cr(op)[0],to:"hand"})', ['bounce'])
    step('two die at once', 'put(me); put(op)', ['enter'])
    step('two die at once (2)', 'fxdo({k:"move",iid:cr(me)[0],to:"graveyard"}); fxdo({k:"move",iid:cr(op)[0],to:"graveyard"})', ['die'])
    step('tokens', 'fxdo({k:"token",p:me,n:2,card:tokenCard(TOKENS[3])})', ['token'])
    step('a token leaves', 'fxdo({k:"move",iid:P[me].zones.battlefield.find(i=>G.cards[i].token),to:"graveyard"})', ['die'])
    step('one more for them', 'window.__i=put(op)', ['enter'])
    step('control changes', 'fxdo({k:"control",iid:window.__i,to:me})', ['steal'])
    step('mill', 'fxdo({k:"mill",p:op,n:3})', ['mill'])
    step('you draw', 'fxdo({k:"draw",p:me,n:2})', ['draw'])
    step('they draw', 'fxdo({k:"draw",p:op,n:2})', ['draw'])
    step('you discard', 'fxdo({k:"move",iid:P[me].zones.hand[0],to:"graveyard"})', ['discard'])
    step('they discard', 'fxdo({k:"move",iid:P[op].zones.hand[0],to:"graveyard"})', ['discard'])
    step('life up and down', 'fxdo({k:"life",p:me,d:5}); fxdo({k:"life",p:op,d:-4})', ['life'])
    step('poison', 'fxdo({k:"poison",p:op,d:1})', ['poison'])
    step('back from the graveyard', 'fxdo({k:"move",iid:P[op].zones.graveyard[0],to:"hand"})', ['draw'])
    step('onto the library', 'fxdo({k:"move",iid:P[me].zones.hand[0],to:"library",pos:"top"})', ['tuck'])
    step('a spell is cast', 'for(let n=0;n<9;n++) fxdo({k:"mana",p:me,col:"G"}); let h=P[me].zones.hand.find(i=>isC(G.db[G.cards[i].id])); if(!h){h=lib(me,isC); fxdo({k:"move",iid:h,to:"hand"});} __T.last=[]; G.stack=[]; const r=act(G,{t:"cast",iid:h}); if(!r.ok) throw new Error(r.why); window.__keep=G.stack.slice()', ['cast'])
    got = B.ev('(()=>{const G=S.game; __T.last=[]; const it=G.stack.find(x=>x.ab==null); if(!it) return ["stack empty"]; const r=act(G,{t:"fx",k:"counter",iid:it.iid}); afterAct(); return __T.last;})()'); pg.wait_for_timeout(650)
    C.ok('and countered', 'counter' in got, got)
    step('one more for you', 'window.__i=put(me)', ['enter'])
    step('tapping', 'fxdo({k:"tap",iid:window.__i})', ['tap'])
    B.ev("save('sb.fullctl',false)")
    C.ok('playing them out raised nothing', not B.ev('__T.exc'), B.ev('__T.exc'))
    pg.wait_for_timeout(2500)
    C.ok('the effects layer cleaned up after itself', B.ev('document.querySelector("#fxlayer")?document.querySelector("#fxlayer").children.length:0') <= 2)
    C.ok('no page errors', not B.errs, B.errs[:3]); C.ok('no warnings', not B.warns, B.warns[:3])
    B.close()
C.done()
