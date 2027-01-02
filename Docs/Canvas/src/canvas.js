const $=s=>document.querySelector(s),$$=s=>[...document.querySelectorAll(s)];
const initial='<!doctype html>'+document.documentElement.outerHTML;
const root=document.documentElement,main=$('main'),mobile=matchMedia('(max-width:1000px)');
const flows=JSON.parse($('#flows').textContent),assets=JSON.parse($('#artifacts').textContent);
// Reuse one URL per bundled face and illustration across the 390px frames.
for(const key of ['fonts','art'])assets[key]=assets[key].replace(/data:([^;]+);base64,([A-Za-z0-9+/=]+)/g,(src,type,b64)=>{
 try{const bytes=Uint8Array.from(atob(b64),c=>c.charCodeAt(0));return URL.createObjectURL(new Blob([bytes],{type}))}catch{return src}
});
const style=document.createElement('style');style.textContent=assets.fonts;document.head.append(style);
const icons={sidebar:'M3 4H21V20H3Z M9 4V20',board:'M3 4H10V20H3ZM14 4H21V20H14Z',map:'M2 9H8V15H2ZM16 3H22V9H16ZM16 15H22V21H16ZM8 12H12V6H16M12 12V18H16',sun:'M12 2V4M12 20V22M2 12H4M20 12H22M5 5L6 6M18 18L19 19M5 19L6 18M18 6L19 5M17 12a5 5 0 1 1-10 0a5 5 0 1 1 10 0',moon:'M20.5 14A9 9 0 0 1 10 3a9 9 0 1 0 10.5 11Z',save:'M12 3V16M7 11L12 16L17 11M4 15V21H20V15',search:'M17 10a7 7 0 1 1-14 0a7 7 0 1 1 14 0M15 15L21 21',help:'M22 12a10 10 0 1 1-20 0a10 10 0 1 1 20 0M9 9a3 3 0 1 1 4 3Q12 12 12 14M12 17h.1',minus:'M5 12H19',plus:'M5 12H19M12 5V19',back:'M15 5L8 12L15 19',next:'M9 5L16 12L9 19',close:'M6 6L18 18M6 18L18 6',compare:'M3 5H9V19H3ZM15 5H21V19H15ZM12 2V22',reset:'M4 10a8 8 0 1 1 2 8M4 4V10H10'};
const icon=i=>`<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${icons[i]}"/></svg>`;
for(const el of $$('[data-i]'))el.innerHTML=icon(el.dataset.i);
const esc=s=>String(s).replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;').replaceAll('"','&quot;');
const num=n=>String(n+1).padStart(2,'0'),pressed=(el,v)=>el.setAttribute('aria-pressed',String(v));
let actual=false;
let theme=root.dataset.theme||'ink',zoom=0,isMap=false,at=0,focusID='',otherID='',reveal=null,adding='',dirty=false;
let observer,noticeTimer;
const allIDs=()=>flows.flatMap((f,i)=>f[2].map((_,j)=>i+'-'+j));
const parts=id=>id.split('-').map(Number);
const get=id=>{const [i,j]=parts(id);return flows[i][2][j]};
const statusOf=t=>t[4]?'Screenshot':t[2]==='reference'?'App reference':t[2]==='option'?'Design option':'Prototype';
const info=id=>flows[parts(id)[0]][0]+' / '+get(id)[1];
const notice=t=>{$('#status').textContent=t;clearTimeout(noticeTimer);noticeTimer=setTimeout(()=>$('#status').textContent='',3400)};
function documentFor(t){
 const [key,,kind]=t;
 let html,scene=false;
 const variants={pace:'pace',review:'review',prices:'prices',past:'review&month=last',change:'review&change',rice:'prices&rice',receipts:'prices&receipts'};
 if(kind==='reference'||key==='notes'){html=assets.ref.replace('__KEY__',key).replace('__THEME__',theme);scene=['historical','answer','settings'].includes(key)}
 else if(['widgets','comparisonStudy'].includes(key)){html=assets.concepts.replace('__THEME__',theme).replace('__CLASS__',key==='widgets'?'embedded widgets':'embedded');scene=key==='widgets'}
 else if(key.startsWith('category-'))html=assets.category.replace('__THEME__',theme).replace('__VIEW__',key.slice(9))
 else if(variants[key]){html=assets.trends.replace('__QUERY__','theme='+theme+'&view='+variants[key]);scene=variants[key].startsWith('review')}
 else{
  const report=['report','weekReport','yearReport','paceSheet','closed','scope','groceries','weeklyGroceries','item','purchases'].includes(key);
  const per=['weekly','weeks','crossWeek'].includes(key)?'weekly':/Ring(Only)?$/.test(key)||['monthly','periodExpenses','groups','categoryChart','chartDetail','month','fold','ask'].includes(key)?'monthly':key==='yearly'?'yearly':'daily';
  const query='theme='+theme+'&frame='+key+'&period='+per+'&scale=sqrt&mobile'+(key==='empty'?'&demo=blank':'')+(['saved','compose'].includes(key)?'&saved':'')+(report?'&report':'');
  html=assets.journal.replace('PREVIEW_QUERY',query);scene=report;
 }
 return html.replace('__FONTS__',assets.fonts).replace('__ART__',scene?assets.art:'');
}
function mount(el,id,live=false){
 const t=get(id);
 if(t[4]){const img=new Image();img.src=t[4];img.alt=t[1];el.replaceChildren(img);return}
 const frame=document.createElement('iframe');frame.title=info(id);
 if(!live){frame.inert=true;frame.tabIndex=-1;frame.onload=()=>{
  const doc=frame.contentDocument;if(doc?.activeElement?.matches('button,input'))doc.activeElement.blur()
 }}
 else frame.onload=()=>frame.contentDocument?.addEventListener('keydown',e=>{
  if(e.key==='Escape'&&!frame.contentDocument.querySelector('dialog[open],.panel')&&!e.target.matches('input,select,textarea'))closeInspector();
 });
 frame.srcdoc=documentFor(t);el.replaceChildren(frame);
}
function compute(){
 const width=main.clientWidth,style=getComputedStyle(root);
 const gap=parseFloat(style.getPropertyValue('--gap')),pad=parseFloat(style.getPropertyValue('--space'));
 const count=width<595?1:width<885?2:width<1150?3:4;
 const scale=zoom||Math.min(1,Math.max(.49,(main.clientHeight-(width<595?119:140))/844),(width-2*pad-(count-1)*gap)/(390*count));
 root.style.setProperty('--s',scale);root.style.setProperty('--w',scale*390+'px');root.style.setProperty('--h',scale*844+'px');
 $('#fit').textContent=Math.round(scale*100)+'%';$('#minus').disabled=scale<=.4;$('#plus').disabled=scale>=1.3;
}
function changeZoom(z){
 const lefts=$$('.track').map(track=>track.scrollLeft/(track.scrollWidth||1));
 zoom=z;compute();
 $$('.track').forEach((track,i)=>{track.scrollLeft=lefts[i]*track.scrollWidth;updateArrows(track)});
 if(!isMap)jump(at,false)
}
function sidebar(){
 const q=$('#search').value.trim().toLowerCase(),matches=allIDs().filter(id=>info(id).toLowerCase().includes(q));
 $('#counts').textContent=q?matches.length+' results':flows.length+' flows  ·  '+allIDs().length+' screens';
 $('nav').innerHTML=q?matches.map(id=>`<button data-open="${id}"><span>${esc(get(id)[1])}<small>${esc(flows[parts(id)[0]][0])}</small></span></button>`).join('')||'<p>No matching screens.</p>':flows.map(([name,desc,cards],i)=>`<button data-jump="${i}" class="${i===at?'on':''}"><em>${num(i)}</em>${esc(name)}<b>${cards.length}</b></button>`).join('');
}
function jump(i,hide=true){
 const el=$$('.lane')[i];if(!el)return;
 at=i;main.scrollTop=el.offsetTop;
 if(hide&&mobile.matches)document.body.classList.add('collapsed');
 if(hide)$('#search').value='';sidebar();
}
function updateArrows(t){
 const [l,r]=t.parentElement.querySelectorAll('.laneHead button');if(!l)return;
 const max=t.scrollWidth-t.clientWidth;
 l.hidden=r.hidden=max<3;
 l.disabled=t.scrollLeft<3;r.disabled=t.scrollLeft>=max-2;
}
function tool(i,attr,label,cls=''){return `<button class="${cls}" ${attr} title="${esc(label)}" aria-label="${esc(label)}">${icon(i)}</button>`}
function card(t,id){
 const [key,name,type]=t;const title=esc(name),label=`<span>${title}</span>`;
 const alt=t[3]?(t[5]??type==='option'):['pace','review','prices'].includes(key);
 const css=(type||'prototype')+(alt?' alt':'')+(t[4]?' custom':'');
 if(isMap)return `<button data-open="${id}" class="${css}"><span class="label">${label}</span></button>`;
 return `<div class="card ${css}"><div class="caption">
 <button data-open="${id}" class="label" title="${title} · ${statusOf(t)}">${label}</button>
 ${t[3]?tool('close','data-remove="'+id+'"','Remove added screen'):''}
 ${tool('compare','data-compare="'+id+'"','Compare '+name)}
 ${tool('plus','data-add="'+id+'"','Add beside '+name,'insert')}
 </div><button data-open="${id}" class="preview" aria-label="Inspect ${title}"></button></div>`
}
function board(){
 observer?.disconnect();
 main.classList.toggle('map',isMap);pressed($('#boardMode'),!isMap);pressed($('#mapMode'),isMap);$('.zoom').hidden=isMap;
 main.innerHTML=flows.map(([name,desc,items],i)=>`<section class="lane"><div class="laneHead"><span class="ordinal">${num(i)}</span><h2>${esc(name)}</h2><p>${esc(desc)}</p><div class="spacer"></div>
 ${isMap?tool('next','data-go="'+i+'"','Open flow'):tool('back','data-dir="-1"','Scroll left')+tool('next','data-dir="1"','Scroll right')}</div>
 <div class="${isMap?'mapRow':'track'}">${items.map((t,j)=>card(t,i+'-'+j)).join('')}</div></section>`).join('');
 sidebar();compute();
 if(isMap)return;
 observer=new IntersectionObserver(entries=>{
  for(const {target:e,isIntersecting:near} of entries){
   if(!e.isConnected)continue;
   if(near&&!e.children.length)mount(e,e.dataset.open);
   else if(!near)e.replaceChildren();
  }
 },{root:main,rootMargin:'80px 80px'});
 for(const el of $$('.preview'))observer.observe(el);
 for(const el of $$('.track')){updateArrows(el);el.onscroll=()=>updateArrows(el)}
}
main.onscroll=()=>{
 if(isMap)return;
 const list=$$('.lane');let i=list.findLastIndex(el=>el.offsetTop<=main.scrollTop+main.clientHeight*.27);
 if(main.scrollTop+main.clientHeight>=main.scrollHeight-2)i=list.length-1;
 if(i>=0&&i!==at){at=i;for(const b of $$('nav [data-jump]'))b.classList.toggle('on',+b.dataset.jump===at)}
};
let drag=null,prevent=false;
main.onpointerdown=e=>{
 prevent=false;const row=e.target.closest('.track');if(!row||e.pointerType!=='mouse'||e.button!==0)return;
 drag={row,x:e.clientX,y:e.clientY,l:row.scrollLeft,t:main.scrollTop}
};
window.addEventListener('pointermove',e=>{
 if(!drag)return;const {row,x,y,l,t}=drag;
 if(!prevent&&Math.hypot(x-e.clientX,y-e.clientY)<6)return;
 if(!prevent){main.setPointerCapture(e.pointerId);main.classList.add('dragging');prevent=true}
 row.scrollLeft=l+x-e.clientX;main.scrollTop=t+y-e.clientY
});
function endDrag(){drag=null;main.classList.remove('dragging');setTimeout(()=>prevent=false,0)}
window.addEventListener('pointerup',endDrag);window.addEventListener('pointercancel',endDrag);
function choices(active,skip,uploads=true){
 return flows.map(([name,,items],i)=>`<optgroup label="${esc(name)}">${items.map((t,j)=>{
  const id=i+'-'+j;return id===skip||!uploads&&t[4]?'':`<option value="${id}" ${id===active?'selected':''}>${esc(name)} / ${esc(t[1])}</option>`
 }).join('')}</optgroup>`).join('')
}
function fitInspector(){
 const full=innerWidth<761?1:otherID?2:1;
 const s=actual?1:Math.max(.24,Math.min(1,(innerWidth-24-26*(full-1))/390/full,($('#inspector').clientHeight-$('#inspector .inspect-head').offsetHeight-64)/844));
 pressed($('#actual'),actual);
 const grid=$('.inspect-grid');grid.classList.toggle('actual',actual);grid.style.setProperty('--s',s);grid.style.setProperty('--w',s*390+'px');grid.style.setProperty('--h',s*844+'px')
}
function neighbor(id){
 const [i,j]=parts(id);
 return i+'-'+(j===flows[i][2].length-1?j-1:j+1)
}
function inspect(id,second=''){
 if(!id)return;
 if(!focusID)actual=false;
 if(!focusID)reveal=document.activeElement;
 focusID=id;otherID=id===second?'':second;
 $('#inspector').hidden=false;$('.workspace').inert=true;$('#toolbar').inert=true;
 const idx=allIDs().indexOf(id);
 $('#previous').disabled=!idx;$('#next').disabled=idx===allIDs().length-1;
 $('#first').innerHTML=choices(id);pressed($('#compare'),!!otherID);$('#colour').innerHTML=icon(theme==='ink'?'sun':'moon');
 const grid=$('.inspect-grid');grid.innerHTML=[id,otherID].filter(Boolean).map((key,k)=>`<div><div class="frameTitle">${k?'<select id="second" aria-label="Compare with">'+choices(key,id)+'</select>':'<span>'+esc(get(id)[1])+'</span><small>'+statusOf(get(id))+' · 390 × 844</small>'}</div><div class="screen"></div></div>`).join('');
 fitInspector();grid.scrollLeft=0;
 $$('.screen').forEach((el,k)=>mount(el,k?otherID:id,true));
 if(otherID){$('#second').onchange=e=>inspect(id,e.target.value);if(innerWidth<761)notice('Swipe sideways to compare')}
 $('#close').focus({preventScroll:true});
}
function closeInspector(){
 if(!focusID)return;
 $('#inspector').hidden=true;$('.workspace').inert=false;$('#toolbar').inert=false;
 $('.inspect-grid').replaceChildren();
 const [i,j]=parts(focusID);focusID=otherID='';jump(i);
 const el=main.querySelector('[data-open="'+i+'-'+j+'"]');
 if(el)el.scrollIntoView({block:'nearest',inline:'center'});
 (el||reveal)?.focus({preventScroll:true})
}
function advance(dir){const ids=allIDs(),id=ids[ids.indexOf(focusID)+dir];if(id)inspect(id,id===otherID?focusID:otherID)}
window.addEventListener('message',e=>{
 if(!focusID)return;
 if(['historical','item','entryOriginal','edit','correctedAmount'].includes(e.data?.entryScreen)){
  const index=$$('.screen iframe').findIndex(f=>f.contentWindow===e.source);
  if(index<0)return;
  const target=allIDs().find(id=>get(id)[0]===e.data.entryScreen);
  if(index)inspect(focusID,target);else inspect(target,otherID);
  return
 }
 if(e.data?.trendExit){
  const i=$$('.screen iframe').findIndex(f=>f.contentWindow===e.source);
  if(i<0)return;
  if(e.data.trendExit==='dismiss'){closeInspector();return}
  const target=allIDs().find(id=>get(id)[0]==='report');
  if(i)inspect(focusID,target);else inspect(target,otherID);
  return
 }
 if(e.data?.explore===undefined)return;
 const list=$$('.screen iframe'),idx=list.findIndex(f=>f.contentWindow===e.source);if(idx<0)return;
 const screenKey=e.data.explore?'groceries':'report';const id=allIDs().find(key=>get(key)[0]===screenKey&&!get(key)[3]);
 if(idx)inspect(focusID,id);else inspect(id,otherID);
 const next=$$('.screen iframe')[idx];if(next)next.addEventListener('load',()=>next.contentWindow.postMessage(e.data,'*'),{once:true})
});
function changeTheme(t){
 theme=t;
 for(const b of $$('[data-theme]'))if(b.tagName==='BUTTON')pressed(b,t===b.dataset.theme);
 for(const p of $$('.preview:has(iframe)')){
  const f=p.firstElementChild,doc=f.contentDocument;
  if(!doc?.body?.firstElementChild||get(p.dataset.open)[0]==='settings'){mount(p,p.dataset.open);continue}
  doc.documentElement.dataset.effective=theme;
  if(doc.getElementById('app'))f.contentWindow.postMessage({theme},'*')
 }
 if(focusID)inspect(focusID,otherID)
}
function addScreen(id){
 adding=id;$('#add form').reset();$('#target').textContent=info(id);
 $('#source').innerHTML='<option value="file">Upload an image</option>'+choices('','',false);
 $('#upload').hidden=false;$('#file').required=true;
 $('#add').showModal()
}
$('#source').onchange=e=>{
 const file=e.target.value==='file';$('#upload').hidden=!file;$('#file').required=file;
 if(!file&&!$('#name').value)$('#name').value=get(e.target.value)[1];
};
$('#add form').onsubmit=async e=>{
 e.preventDefault();const name=$('#name').value.trim();if(!name)return $('#name').focus();
 const src=$('#source').value,option=$('#kind').value==='option';let t;
 if(src==='file'){
  const f=$('#file').files[0];if(!f||!['image/png','image/jpeg','image/webp'].includes(f.type))return;
  const reader=new FileReader();
  const data=await new Promise((res,rej)=>{reader.onload=()=>res(reader.result);reader.onerror=rej;reader.readAsDataURL(f)});
  const img=new Image();img.src=data;
  try{await img.decode()}catch{alert('Please choose a readable PNG, JPEG or WebP.');return}
  t=['image',name,option?'option':'step',true,data];
 }else{
  const orig=get(src);t=[orig[0],name,orig[2]==='reference'?'reference':option?'option':orig[2]||'step',true,null,option];
 }
 const [i,j]=parts(adding);flows[i][2].splice(j+1,0,t);$('#add').close();redraw(i,j+1);
};
function redraw(i,j){
 dirty=true;board();jump(i,false);
 const el=main.querySelector('[data-open="'+i+'-'+j+'"]');el?.scrollIntoView({block:'nearest',inline:'center'});
 notice('Use Save HTML to keep this version.')
}
function save(){
 const text=initial.replace('<html lang="en"', '<html lang="en" data-theme="'+theme+'"').replace(/<html lang="en" data-theme="(ink|paper)" data-theme="(ink|paper)"/,'<html lang="en" data-theme="'+theme+'"')
 .replace(/(<script type="application\/json" id="flows">)[\s\S]*?(<\/script>)/,(_,a,b)=>a+JSON.stringify(flows).replaceAll('<','\\u003c')+b);
 const a=document.createElement('a');a.href=URL.createObjectURL(new Blob([text],{type:'text/html'}));a.download='Sumrise-Canvas.html';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),5000);dirty=false;notice('Canvas exported as HTML')
}
window.onbeforeunload=e=>{if(dirty){e.preventDefault();e.returnValue=true}};
$('#search').oninput=sidebar;$('#search').onkeydown=e=>{if(e.key==='Enter')$('nav button')?.click()};
function layout(map){const idx=at;isMap=map;board();jump(idx,false)}
function toggleNav(){document.body.classList.toggle('collapsed');changeZoom(zoom)}
$('#navToggle').onclick=toggleNav;$('#veil').onclick=toggleNav;
$('#boardMode').onclick=()=>layout(false);$('#mapMode').onclick=()=>layout(true);
$('#download').onclick=save;$('#help').onclick=()=>$('#guide').showModal();
$('#first').onchange=e=>inspect(e.target.value,otherID);
$('#previous').onclick=()=>advance(-1);$('#next').onclick=()=>advance(1);
$('#actual').onclick=()=>{actual=!actual;fitInspector()};
$('#close').onclick=closeInspector;$('#reset').onclick=()=>inspect(focusID,otherID);
$('#colour').onclick=()=>changeTheme(theme==='ink'?'paper':'ink');
$('#compare').onclick=()=>inspect(focusID,otherID?'':neighbor(focusID));
function adjust(dir){changeZoom(Math.max(.4,Math.min(1.3,Math.round((parseFloat(root.style.getPropertyValue('--s'))+dir*.1)*100)/100)))}
$('#minus').onclick=()=>adjust(-1);$('#plus').onclick=()=>adjust(1);$('#fit').onclick=()=>changeZoom(0);
document.addEventListener('click',e=>{
 if(prevent)return;
 const b=e.target.closest('button');if(!b)return;const d=b.dataset;
 if(d.jump)jump(+d.jump);
 if(d.go){layout(false);jump(+d.go)}
 if(d.theme)changeTheme(d.theme);
 if(d.open)inspect(d.open);
 if(d.compare)inspect(d.compare,neighbor(d.compare));
 if(d.add)addScreen(d.add);
 if(d.remove){const [i,j]=parts(d.remove);if(confirm('Remove this added screen from this copy?')){flows[i][2].splice(j,1);redraw(i,j-1)}}
 if(d.close!==undefined)b.closest('dialog').close();
 if(d.dir){const row=b.closest('section').querySelector('.track');row.scrollBy({left:+d.dir*(row.firstElementChild.offsetWidth+parseInt(getComputedStyle(row).gap)),behavior:matchMedia('(prefers-reduced-motion:reduce)').matches?'instant':'smooth'})}
});
document.addEventListener('keydown',e=>{
 if($('dialog[open]')||e.ctrlKey||e.altKey||e.metaKey)return;
 if(e.key==='Escape'){
  if(focusID)closeInspector();else if($('#search').value){$('#search').value='';sidebar()}else if(mobile.matches)document.body.classList.add('collapsed');return
 }
 if(e.target.matches('input,select'))return;
 if(focusID){if(e.key==='1')$('#actual').click();if(e.key==='ArrowRight')advance(1);if(e.key==='ArrowLeft')advance(-1);return}
 if(e.key==='/'){e.preventDefault();document.body.classList.remove('collapsed');changeZoom(zoom);$('#search').focus()}
 if(e.key==='?')$('#guide').showModal();
 if(!isMap){if(e.key==='0')changeZoom(0);if(e.key==='+'||e.key==='=')adjust(1);if(e.key==='-')adjust(-1)}
});
mobile.onchange=()=>document.body.classList.toggle('collapsed',mobile.matches);
window.onresize=()=>{changeZoom(zoom);if(focusID)fitInspector()};
document.body.classList.toggle('collapsed',mobile.matches);
board();changeTheme(theme);
