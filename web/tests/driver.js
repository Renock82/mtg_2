/* Bench driver: plays the human seat through the real buttons and cards, and records what the effects layer was told. */
(()=>{
  const T=window.__T={counts:{},frozen:null,freezeOn:null,freezeAt:240,log:[],acts:0};
  const oa=fxAnimate, op=fxPlay, od=fxDiff;
  fxDiff=function(G,full){const r=od(G,full); for(const e of r.ev){T.counts[e.t]=(T.counts[e.t]||0)+1;} T.last=r.ev.map(e=>e.t); return r;};
  fxAnimate=function(prev,pack){ oa(prev,pack);
    if(T.freezeOn&&!T.frozen&&pack.ev.some(e=>T.freezeOn.includes(e.t))){
      T.frozen=pack.ev.map(e=>e.t+(e.combat?'*':'')).join(','); T.freezeOn=null; S.aiBusy=true;
      const at=T.freezeAt; document.getAnimations().forEach(a=>{try{a.pause(); a.currentTime=at;}catch(e){}});
    } };
  window.__resume=()=>{document.getAnimations().forEach(a=>{try{a.play();}catch(e){}}); T.frozen=null; S.aiBusy=false; scheduleAI();};
  const vis=el=>!!el&&el.getClientRects().length>0;
  /* returns the element to click next (as a marker attribute), or a state word */
  window.__next=()=>{
    const G=S.game; if(!G) return 'nogame';
    document.querySelectorAll('[data-bench]').forEach(e=>e.removeAttribute('data-bench'));
    const mark=(el,why)=>{el.setAttribute('data-bench','1'); return 'click:'+why;};
    const modal=document.querySelector('#modal');
    if(!modal.hidden){
      const q=s=>modal.querySelector(s);
      if(G.over) return 'over';
      let el;
      if((el=q('[data-pick]:not(.picked)'))&&S.game.prompt&&S.game.prompt.t==='pick'&&!(S.pickSel&&S.pickSel.size>=S.game.prompt.min&&S.pickSel.size>0)) return mark(el,'pick');
      if((el=q('[data-pickok]:not(:disabled)'))) return mark(el,'pickok');
      if((el=q('[data-may="yes"]'))) return mark(el,'may');
      if((el=q('[data-tzpick]'))) return mark(el,'tzpick');
      if((el=q('[data-tzcancel]'))) return mark(el,'tzcancel');
      if((el=q('[data-src-pick]'))) return mark(el,'src');
      if((el=q('[data-keep]'))) return mark(el,'legend');
      if((el=q('[data-cmd]'))) return mark(el,'cmd');
      if((el=q('[data-modal-close]'))) return mark(el,'close');
      return 'modal?';
    }
    if(G.over) return 'over';
    const me=viewerOf(G), a=actorOf(G);
    if(a!==me) return 'wait';
    if(S.tgt){ const t=document.querySelector('#gboard .gcard.tgt, #gboard .ar-portrait.tgt'); if(t) return mark(t,'target'); const c=document.querySelector('[data-g="tgtcancel"],[data-g="tgtskip"]'); return c?mark(c,'tgtcancel'):'tgt?'; }
    const pri=document.querySelector('.ctl-btns .btn.pri:not(:disabled)');
    if(G.phase==='mulligan'){ const k=document.querySelector('[data-g="keep"]'); if(k) return mark(k,'keep'); if(pri) return mark(pri,'pri'); const h=document.querySelector('.ar-hand .gcard:not(.sel)'); return h?mark(h,'bottom'):'mull?'; }
    if(G.players[G.active].discard&&G.active===me){ if(pri) return mark(pri,'discard-ok'); const h=document.querySelector('.ar-hand .gcard:not(.sel)'); return h?mark(h,'discard'):'discard?'; }
    if(G.prio===me&&!G.stack.length&&G.active===me&&(G.step==='main1'||G.step==='main2')){
      const land=[...document.querySelectorAll('.ar-hand .gcard.playable')].find(e=>isLandC(G.db[G.cards[e.dataset.iid].id]));
      if(land) return mark(land,'land');
      T.tried=T.tried||{}; const key=G.turn+':'+G.step;
      const sp=[...document.querySelectorAll('.ar-hand .gcard.playable')].find(e=>!T.tried[key+e.dataset.iid]);
      if(sp){T.tried[key+sp.dataset.iid]=1; return mark(sp,'cast');}
    }
    if(G.step==='attackers'&&G.active===me&&!(G.combat&&G.combat.declared)){
      const all=document.querySelector('[data-g="selall"]'); if(all&&!S.sel.size&&!T['atk'+G.turn]){T['atk'+G.turn]=1; return mark(all,'selall');}
      if(pri) return mark(pri,'attack'); }
    if(G.step==='blockers'&&G.combat&&!G.combat.blocked&&G.active!==me&&!T['blk'+G.turn]){
      const mine=[...document.querySelectorAll('.ar-field.me .ar-lane.perms .gcard:not(.tapped)')].find(e=>!S.blocks[e.dataset.iid]);
      const att=document.querySelector('.ar-field.opp .gcard.atk');
      if(mine&&att&&!S.blkSel&&!Object.keys(S.blocks).length&&!canBlock(G,mine.dataset.iid,att.dataset.iid)) return mark(mine,'blocker');
      if(S.blkSel&&att){T['blk'+G.turn]=1; return mark(att,'block-att');}
    }
    if(pri) return mark(pri,'pri:'+pri.textContent.trim().slice(0,24));
    const stale=document.querySelector('[data-g="tgtcancel"]'); if(stale) return mark(stale,'cancel-stale');
    return 'idle';
  };
})();
