// A tap leaves the picker up. A hold tracks one gesture from the resting dial.
const sundialPicker=(()=>{
 const dial=$('.dial-button'),app=$('#app'),angles=[-38,-13,13,38];
 const shade=document.createElement('div');
 shade.className='orbit-shade';
 shade.hidden=true;
 shade.innerHTML='<div role="dialog" aria-modal="true" aria-label="Daybook view" class="orbit"></div>';
 document.body.append(shade);
 const panel=shade.firstChild;
 let active,drag,held=false;
 // The artwork travels independently of the paper and never fades out.
 function transformDial(opening){
  const orb=panel.querySelector('.orb'),surface=panel.querySelector('.paper'),scale=panel.querySelector('.scale');
  const source=dial.getBoundingClientRect(),box=panel.getBoundingClientRect();
  const x=source.left+source.width/2-box.left-1;
  const y=source.top+source.height/2-box.top-1;
  const shift='translate('+(x-panel.clientWidth*.76)+'px,'+(y-panel.clientHeight*.375)+'px)';
  const duration=reduce.matches?0:opening?240:180;
  const effects=[];
  function move(node,closed,opened){
   const frames=opening?[closed,opened]:[opened,closed];
   // Reverse a quick tap or interrupted hold from its displayed position.
   if(node.getAnimations().length){
    const now=getComputedStyle(node);
    frames[0]=Object.fromEntries(Object.keys(closed).map(k=>[k,now[k]]));
    node.getAnimations().forEach(a=>a.cancel())
   }
   effects.push(node.animate(frames,{duration,easing:'cubic-bezier(.22,.75,.25,1)',fill:'both'}));
  }
  move(orb,{transform:shift+' scale('+source.width/orb.offsetWidth+')'},{transform:'none'});
  move(surface,{left:(x-source.width/2)+'px',top:(y-source.height/2)+'px',width:source.width+'px',height:source.height+'px',borderRadius:source.width/2+'px',borderColor:'transparent'},
       {left:'0px',top:'0px',width:'100%',height:'100%',borderRadius:'17px',borderColor:'var(--rule)'});
  move(scale,{transform:shift+' scale('+source.width/panel.clientWidth+')',opacity:0},{transform:'none',opacity:1});
  return effects
 }
 const ticks=range(61,n=>{
  const a=(n-30)*Math.PI/105;
  const pt=r=>[275-r*Math.cos(a),120+r*Math.sin(a)].map(x=>x.toFixed(2)).join(' ');
  return 'M'+pt(133)+'L'+pt(n%5===0?124:129)
 }).join('');
 function preview(i){
  i=Math.max(0,Math.min(3,i));
  if(i===active)return;
  active=i;
  panel.querySelectorAll('[data-index]').forEach((button,n)=>button.setAttribute('aria-pressed',String(i===n)));
  panel.querySelector('.needle').style.transform='rotate('+(-angles[i])+'deg)';
  const start=monday(selected),end=offset(start,6);
  const key=selected.slice(0,[10,10,7,4][i]);
  const entries=Object.keys(db).filter(k=>i===1?k>=start&&k<=end:k.startsWith(key)).flatMap(k=>db[k]);
  const caption=[weekday(selected,'short')+', '+shorthand(selected),weekText(start),month(selected,'long')+' '+selected.slice(0,4),selected.slice(0,4)][i];
  panel.querySelector('output').innerHTML='<b>'+fmt(sum(entries))+' <small>PKR</small></b><span>'+caption+'</span>'
 }
 function open(focus=false){
  panel.innerHTML='<div class="paper"></div><div class="scale"><svg class="arc" viewBox="0 0 360 240" preserveAspectRatio="none" aria-hidden="true">'+
   '<path d="M191 15 A134 134 0 0 0 191 225" stroke-dasharray="1 4"/><path class="limb" pathLength="1" d="M185 7 A144 144 0 0 0 185 233"/><path d="'+ticks+'"/>'+
   '<g class="needle"><circle cx="131" cy="120" r="8" fill="none"/><path d="M143 120h38"/><path d="M141 120l7-3v6z" fill="currentColor"/></g></svg>'+
   periods.map((p,n)=>{
    const a=angles[n]*Math.PI/180;
    return '<button data-index="'+n+'" style="left:'+((275-144*Math.cos(a))/3.6)+'%;top:'+((120+144*Math.sin(a))/2.4)+'%;--n:'+n+'">'+cap(p)+'</button>'
   }).join('')+'<output aria-live="polite"></output></div><button class="orb" aria-label="Close period picker"></button>';
  const orb=panel.querySelector('.orb');
  showPlate(orb,dialDate(),'orbit');orb.lastElementChild.remove();
  active=null;preview(periods.indexOf(period));
  shade.hidden=false;shade.classList.remove('leaving');
  panel.style.top=Math.min(innerHeight-panel.offsetHeight-6,$('header').getBoundingClientRect().bottom)+'px';
  const opening=transformDial(true);
  opening[0].onfinish=()=>opening.forEach(a=>a.cancel());
  dial.classList.add('lifted');
  dial.setAttribute('aria-expanded','true');app.inert=true;
  if(focus)panel.querySelector('[aria-pressed=true]').focus({preventScroll:true})
 }
 function close(commit=false,focus=false){
  if(drag)clearTimeout(drag.timer);
  drag=null;
  if(shade.hidden||shade.classList.contains('leaving'))return;
  shade.classList.add('leaving');app.inert=false;
  dial.setAttribute('aria-expanded','false');
  if(focus)dial.focus({preventScroll:true});
  if(commit)update(periods[active],null);
  const orb=panel.querySelector('.orb');
  if(commit)turnPlate(orb.firstChild,dialDate(),true);
  const closing=transformDial(false);
  closing[0].onfinish=()=>{
   if(panel.querySelector('.orb')!==orb)return;
   shade.hidden=true;panel.replaceChildren();dial.classList.remove('lifted')
  }
 }
 function start(e,within){
  if(!e.isPrimary||e.button!==0||drag)return;
  held=false;
  const g=drag={onArc:false,id:e.pointerId,x:e.clientX,y:e.clientY,base:within?active:periods.indexOf(period),absolute:!!e.target.closest('[data-index]'),ready:within};
  if(!within)g.timer=setTimeout(()=>{held=g.ready=true;open()},280)
 }
 function move(e){
  if(!drag||e.pointerId!==drag.id)return;
  const dy=e.clientY-drag.y;
  if(!drag.ready){
   if(Math.hypot(e.clientX-drag.x,dy)>12){clearTimeout(drag.timer);held=true}
   return
  }
  const x=e.clientX-panel.offsetLeft,y=e.clientY-panel.offsetTop;
  if(x<panel.offsetWidth*.55)drag.absolute=true;
  if(!drag.absolute&&Math.abs(dy)<9&&!drag.moved)return;
  drag.moved=true;
  const margin=drag.absolute&&!drag.onArc?0:3;
  drag.onArc=drag.absolute;
  const position=drag.absolute?y:dy;
  const boundary=n=>drag.absolute?panel.offsetHeight*[.247,.5,.753][n]:(n-drag.base+.5)*29;
  let n=active;
  while(n<periods.length-1&&position>boundary(n)+margin)n++;
  while(n>0&&position<boundary(n-1)-margin)n--;
  preview(n)
 }
 function finish(e){
  if(!drag||e.pointerId!==drag.id)return;
  clearTimeout(drag.timer);
  if(drag.ready&&drag.moved)move(e);
  const commit=drag.moved;
  drag=null;
  if(commit){held=true;close(true)}
 }
 dial.onpointerdown=e=>start(e,false);
 panel.onpointerdown=e=>start(e,true);
 dial.oncontextmenu=panel.oncontextmenu=e=>e.preventDefault();
 dial.onclick=e=>{if(!held||!e.detail)open(!e.detail)};
 panel.onclick=e=>{
  if(held&&e.detail)return;
  const button=e.target.closest('button');
  if(!button)return;
  if(button.classList.contains('orb'))close(false,true);
  else{preview(+button.dataset.index);close(true,!e.detail)}
 };
 shade.onclick=e=>{if(e.target===shade&&!held)close()};
 window.addEventListener('pointerdown',e=>{if(e.isPrimary)held=false;else if(drag)close()},true);
 window.addEventListener('pointermove',move,true);
 window.addEventListener('pointerup',finish,true);
 window.addEventListener('pointercancel',e=>{if(drag?.id===e.pointerId)close()},true);
 window.addEventListener('blur',()=>{if(drag)close()});
 document.addEventListener('keydown',e=>{
  if(!app.inert)return;
  const keys=['ArrowUp','ArrowLeft','ArrowDown','ArrowRight'];
  if(e.key==='Escape'){close(false,true);e.preventDefault()}
  else if(keys.includes(e.key)){
   e.preventDefault();preview((active+(keys.indexOf(e.key)<2?3:1))%4);
   panel.querySelector('[aria-pressed=true]').focus({preventScroll:true})
  }else if(e.key==='Tab'){
   const buttons=[...panel.querySelectorAll('button')],pos=buttons.indexOf(document.activeElement);
   e.preventDefault();buttons[(pos+(e.shiftKey?buttons.length-1:1))%buttons.length].focus({preventScroll:true})
  }else if((e.key==='Enter'||e.key===' ')&&!panel.contains(document.activeElement)){e.preventDefault();close(true,true)}
 });
 return {open,preview}
})();
