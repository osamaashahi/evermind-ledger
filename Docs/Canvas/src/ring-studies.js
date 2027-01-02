// The live Daybook and comparison frames share drawing and hit targets.
function ringStudy(chart,groups,slices,rows,style,only){
 // Scale the engraving independently of the labels and the hit area.
 const variant=opt.get('frame');
 const ash=variant==='etchedAshRing';
 const soft=style==='etched'&&!only&&!ash&&variant!=='etchedMutedRing';
 const size=ash?116/158:soft?132/158:1;
 const pigment=i=>{
  const base='var(--soft-'+rows[i].key+',var(--soft-other))';
  if(size===1)return base;
  const gray='color-mix(in srgb,var(--neutral) 55%,var(--bg))';
  return 'color-mix(in srgb,'+base+' '+(ash?26:54)+'%,'+gray+')'
 };
 const turn=2*Math.PI;
 const pt=(a,r)=>[Math.sin(a)*r,-Math.cos(a)*r];
 const pair=xy=>xy.map(v=>v.toFixed(2)).join(' ');
 const marks=style==='etched'?'<defs><g id="rim">'+engraving(Math.round(204*size))+'</g></defs>':'';

 function etched(lo,hi,i){
  // Split the frame between ticks so a boundary never cuts a compass star.
  const arc=(r,a,b)=>'M'+pair(pt(a,r))+'A'+r+' '+r+' 0 '+(b-a>Math.PI?1:0)+' 1 '+pair(pt(b,r));
  const edge=fraction=>(Math.ceil(fraction*60)-.5)*turn/60;
  const start=edge(slices[i].start),end=edge(slices[i].end);
  const rim=end-start>=turn-1e-6?'<use href="#rim"/>':start===end?'':
   '<clipPath id="rim-'+i+'"><path d="'+arc(90,start,end)+'L0 0Z"/></clipPath><use href="#rim" clip-path="url(#rim-'+i+')"/>';
  const lines=etchedArc({...slices[i],ink:pigment(i)},i,21);
  // SVG masks don't limit pointer hit testing. Trace the arc for taps.
  const hit=slices.length===1?'<circle r="64"/>':'<path d="'+arc(64,lo,hi)+'"/>';
  return {pin:60*size,face:'<g transform="scale('+.92*size+')" stroke-linecap="butt"><g pointer-events="none">'+rim+lines+'</g><g stroke="transparent" stroke-width="'+33/size+'">'+hit+'</g></g>'}
 }

 function relief(lo,hi,i){
  // Each share has a peak at its midpoint and a pass at either edge.
  const peak=t=>{
   const h=Math.pow(Math.abs(Math.sin(Math.PI*t)),1.45);
   return 48+24*h+Math.sin(6*Math.PI*t+i)*3*h+Math.sin(17*Math.PI*t)*1.2*h
  };
  const n=Math.max(36,Math.ceil(37*(hi-lo)));
  const trace=(radius,reverse=false)=>Array.from({length:n+1},(_,j)=>{
   const t=(reverse?n-j:j)/n;
   return pair(pt(lo+(hi-lo)*t,radius(t)))
  }).join('L');
  const band=(a,b)=>'M'+trace(a)+'L'+trace(()=>b,true)+'Z';
  let face='<path d="'+band(peak,40)+'" stroke-width=".84" fill="currentColor" fill-opacity=".12"/>'+
   '<path d="M'+trace(()=>37)+'" stroke-width=".7" opacity=".48"/>';
  for(let layer=1;layer<=12;layer++){
   const k=layer/13;
   const ridge=t=>40+(peak(t)-40)*k+Math.sin(Math.PI*t*4+k*4)*Math.sin(k*Math.PI)*1.75;
   face+='<path d="M'+trace(ridge)+'" stroke-width="'+(layer%4===0?1:.55)+'" opacity="'+(.29+.53*k)+'"/>'
  }
  face+='<path d="'+band(()=>77,35)+'" fill="transparent" stroke="none"/>';
  return {face,pin:peak(.5)}
 }
 const data=slices.map(({start,end,gap},i)=>{
  const space=Math.min((end-start)*.14,gap*1.85);
  const lo=(start+space)*turn,hi=(end-space)*turn;
  const {face,pin}=style==='etched'?etched(lo,hi,i):relief(lo,hi,i);
  const [x,y]=pt((lo+hi)/2,pin);
  return {i,x,y,side:x<0?-1:1,face}
 });
 const sides=[-1,1].map(side=>data.filter(d=>d.side===side).sort((a,b)=>a.y-b.y));
 const height=Math.max(ash?160:soft?174:198,...sides.map(list=>list.length*48+8));
 for(const side of sides){
  // Preserve the order on each side and reserve a full tap target per label.
  let last=-Infinity;
  side.forEach((d,i)=>{
   const bottom=height/2-23-48*(side.length-1-i);
   d.lineY=Math.min(bottom,Math.max(-height/2+23,last+48,d.y*1.41));
   last=d.lineY
  })
 }
 function route(x,y,lineY,side,dx=0,dy=0){
  const elbow=side*Math.max(64,Math.abs(x)+14);
  return 'M'+pair([x+dx,y+dy])+'L'+pair([elbow,lineY])+'H'+side*99
 }
 chart.classList.add('study-ring','muted',style);
 chart.style.aspectRatio='346 / '+height;
 chart.setAttribute('role','group');
 chart.setAttribute('aria-label','Spending by category in PKR');
 chart.innerHTML='<svg viewBox="-173 '+(-height/2)+' 346 '+height+'">'+marks+
  data.map(({i,face,x,y,lineY,side})=>{
   const xx=side*171,anchor=side===1?'end':'start';
   const item=cap(rows[i].key);
   const fit=item.length>10?' textLength="74" lengthAdjust="spacingAndGlyphs"':'';
   return '<g data-slice="'+i+'" style="--pigment:'+pigment(i)+'" role="button" tabindex="0" aria-label="'+item+', PKR '+fmt(rows[i].value)+'"><g class="ring-arc">'+face+'</g>'+
    '<g class="callout"><path d="'+route(x,y,lineY,side)+'" stroke-width=".85"/>'+
    '<circle cx="'+x+'" cy="'+y+'" r="2.2" fill="currentColor" stroke="var(--bg)" stroke-width="1"/>'+
    '<text text-anchor="'+anchor+'" x="'+xx+'" y="'+(lineY-5)+'"'+fit+'>'+item+'</text>'+
    '<text text-anchor="'+anchor+'" x="'+xx+'" y="'+(lineY+16)+'" class="price">'+fmt(rows[i].value)+'</text>'+
    '<rect x="'+(side===1?92:-173)+'" y="'+(lineY-22)+'" width="81" height="44" fill="transparent" stroke="none"/></g></g>'
  }).join('')+'</svg>';
 const parts=chart.querySelectorAll('[data-slice]');
 const register=groups[0].parentNode;
 register.classList.toggle('only-selection',only);

 function select(event){
  const target=event.target.closest('[data-slice]');
  if(!target)return;
  const group=groups[Number(target.dataset.slice)];
  group.querySelector('summary').click()
 }
 chart.onclick=select;
 chart.onkeydown=e=>{
  if(e.key==='Enter'||e.key===' '){e.preventDefault();select(e)}
 };
 // Keep the label and elbow anchored. Only the pin and its end of the
 // leader move with the face, including when selection changes mid-motion.
 const lifts=Array.from(parts,(part,i)=>{
  const {x,y,side,lineY}=data[i];
  const arc=part.querySelector('.ring-arc'),pin=part.querySelector('.callout circle');
  const line=part.querySelector('.callout path');
  const length=Math.hypot(x,y);
  let progress=0,goal=0,frame;
  return target=>{
   if(goal===target)return;
   goal=target;
   cancelAnimationFrame(frame);
   const start=progress,then=performance.now();
   function tick(now){
    const t=reduce.matches?1:Math.min(1,Math.max(0,(now-then)/210));
    progress=start+(target-start)*(1-(1-t)**3);
    const scale=1+progress*.055;
    const delta=parts.length===1?scale-1:progress*6.5*size/length;
    const dx=x*delta,dy=y*delta;
    const move='translate('+pair([dx,dy])+')';
    arc.setAttribute('transform',parts.length===1?'scale('+scale+')':move);
    pin.setAttribute('transform',move);
    line.setAttribute('d',route(x,y,lineY,side,dx,dy));
    if(t<1)frame=requestAnimationFrame(tick)
   }
   tick(then)
  }
 });
 return function draw(){
  const selected=groups.findIndex(g=>g.open);
  parts.forEach((g,i)=>{
   lifts[i](i===selected?1:0);
   g.classList.toggle('picked',i===selected);
   g.classList.toggle('unpicked',selected>=0&&i!==selected);
   g.setAttribute('aria-pressed',String(i===selected));
   groups[i].classList.toggle('chosen',i===selected);
   groups[i].style.setProperty('--slice',pigment(i))
  })
 }
}
