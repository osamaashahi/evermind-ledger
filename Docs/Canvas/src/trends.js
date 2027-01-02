const $=s=>document.querySelector(s), $$=s=>[...document.querySelectorAll(s)];
const params=new URLSearchParams(location.search);
let m=params.get("month")==="last"?1:2, omit=false, product="Milk", v=Math.max(0,['pace','review','prices'].indexOf(params.get('view')));
if(params.get('theme')==='paper')document.documentElement.dataset.effective='paper';
const names=['October','November','December'],short=names.map(n=>n.slice(0,3));
const cap=s=>s[0].toUpperCase()+s.slice(1), fmt=n=>n.toLocaleString('en-US'), diff=n=>(n>0?'+':n<0?'−':'')+fmt(Math.abs(n));
const glyph=d=>'<svg aria-hidden="true" viewBox="0 0 24 24"><path d="'+d+'"/></svg>';
const arrow=glyph('m9 5 7 7-7 7'),down=glyph('m5 9 7 7 7-7');
const stock={
 Milk:['L',[200,210,230],[[[1,3],[5,3],[10,4],[16,2],[21,3],[26,3]],[[1,3],[5,3],[10,3],[14,3],[20,4],[24,4]],[[1,4],[6,4],[12,4],[17,4]]]],
 Bread:['loaf',[150,170,180],[[[2,2],[7,2],[14,2],[19,2],[26,1]],[[1,2],[8,2],[14,2],[20,2],[29,2]],[[1,2],[7,2],[14,2]]]],
 Rice:['kg',[390,400,380],[[[7,5],[21,5]],[[3,4],[13,2],[24,4]],[[4,5],[14,3]]]],
 Eggs:['dozen',[350,320,360],[[[5,2],[12,1],[17,1],[25,2]],[[4,2],[13,2],[21,1],[28,1]],[[4,1],[11,2]]]]
};
const db=[
 [[1,2200],[5,850],[10,1120],[12,740],[18,930],[21,920],[25,1020],[28,510]],
 [[1,1800],[4,950],[8,900],[9,1250],[14,1040],[17,1450],[23,1460],[27,1550],[29,1250]],
 [[1,1950],[3,850],[6,740],[9,1100],[11,930],[16,950]]
].map((d,i)=>{
 const items=[];
 const add=(cat,label,rows)=>rows.forEach(([day,paid,qty])=>items.push({cat,label,day,paid,qty}));
 add('dining','Eating out',d);
 add('transport','Ride',[[[2,650],[7,700],[11,740],[16,600],[20,560],[26,720]],[[2,640],[6,780],[11,810],[17,760],[22,610],[29,750]],[[2,820],[5,650],[9,1110],[13,950],[18,740]]][i]);
 add('household','Cleaning supplies',[[[4,1400],[16,800],[27,1450]],[[4,1300],[16,700],[27,1650]],[[4,1050],[15,850]]][i]);
 if(i===2)add('household','Washing machine repair',[[12,6800]]);
 if(i===1)add('health','Dental visit',[[22,4200]]);
 add('groceries','Fruit & vegetables',[[[3,2150],[11,1840],[17,1130],[23,1850]],[[3,2250],[11,2300],[16,1520],[23,2040]],[[3,1500],[11,1150],[18,1320]]][i]);
 add('utilities','Electricity',[[7,[5350,4680,4380][i]]]);
 add('utilities','Internet',[[13,2800]]);
 for(const [label,[unit,prices,orders]] of Object.entries(stock))add('groceries',label,orders[i].map(([day,q])=>[day,q*prices[i],q]));
 return items.sort((a,b)=>a.day-b.day)
});
const sum=(list,key='paid')=>list.reduce((s,r)=>s+r[key],0);
const end=()=>m===2?18:30;
const range=(i,d=end())=>m===1&&d===30?names[i]:'1–'+d+' '+short[i];
const rows=(i,day=end())=>db[i].filter(r=>r.day<=(m===1&&day===30&&i===0?31:day));
const buckets=(a,b)=>[...new Set([...a,...b].map(r=>r.cat))].map(cat=>{
 const left=sum(a.filter(r=>r.cat===cat)),right=sum(b.filter(r=>r.cat===cat));
 return {cat,left,right,delta:left-right}
}).sort((a,b)=>Math.abs(b.delta)-Math.abs(a.delta));
const mast=title=>`<header><h2>${title}</h2><label>${m===2?'1–18 Dec':'November'} 2026 ${down}<select aria-label="Comparison period"><option value="2" ${m===2?'selected':''}>1–18 December</option><option value="1" ${m===1?'selected':''}>November</option></select></label></header>`;
const title=(name,hint='')=>`<div class="heading"><h3>${name}</h3><small>${hint}</small></div>`;
const entryList=(a,b,d=end())=>[a,b].map((arr,k)=>`<div class="entries"><h3>${range(m-k,d)} <span>${fmt(sum(arr))} PKR</span></h3>${arr.length?arr.map(r=>`<p><small>${short[m-k]} ${r.day}</small><span>${r.label}${r.qty?' · '+r.qty+' '+unitLabel(r.label,r.qty):''}</span><b>${fmt(r.paid)}</b></p>`).join(''):'<p>No entries</p>'}</div>`).join('');
function show(a,heading,content){
 const panel=document.createElement('div');
 panel.className='panel';panel.innerHTML=`<header><button class="back">${glyph('m15 5-7 7 7 7')} Back</button><h3>${heading}</h3></header><div class="inner">${content}</div>`;
 const target=document.activeElement,main=a.firstElementChild;main.inert=true;
 a.append(panel);panel.querySelector('.back').focus({preventScroll:true});
 panel.querySelector('.back').onclick=()=>{panel.remove();main.inert=false;target?.focus({preventScroll:true})}
}
const catRows=(a,b)=>buckets(a,b).map(({cat,left,right,delta})=>`<button class="row" data-cat="${cat}">${stampFor(cat)}<span>${cap(cat)}<small>${fmt(right)} → ${fmt(left)}</small></span><i></i><strong>${diff(delta)}</strong>${arrow}</button>`).join('');
const special=()=>m===2?'Washing machine repair':'Dental visit';
const keep=r=>!omit||r.label!==special();
const holder=(id,body)=>{$(id).innerHTML='<div class="page">'+body+'</div>'};

function chart(){
 const n=m===1?31:end(),x=d=>18+(d-1)*320/(n-1),peak=Math.max(sum(rows(m)),sum(rows(m-1)));
 const point=(i,d)=>[x(d),134-110*sum(db[i].filter(r=>r.day<=d))/peak];
 const points=i=>Array.from({length:n},(_,j)=>point(i,j+1));
 const curve=a=>a.reduce((s,[x,y],i)=>{if(!i)return 'M'+x+' '+y;const [px,py]=a[i-1],mid=(x+px)/2;return s+' C'+mid+' '+py+' '+mid+' '+y+' '+x+' '+y},'');
 const line=curve(points(m).slice(0,end())),last=curve(points(m-1)),area=line+' V142 H18Z';
 const dates=m===2?[1,5,9,13,18]:[1,8,15,22,31];
 const seq=Array.from({length:52},(_,i)=>{const u=10+(i*197.15)%304,w=7+48*((Math.sin(137.32*i)*731.17+734)%1);return `<circle cx="${u}" cy="${w}" r="${.36+i%4*.17}" opacity="${.35+.07*(i%5)}"/>`}).join('');
 return `<div class="graph"><svg viewBox="0 0 356 168" aria-hidden="true">
 <defs><linearGradient id="wash" x2="0" y2="1"><stop stop-color="var(--graph)" stop-opacity=".35"/><stop offset="1" stop-color="var(--graph)" stop-opacity="0"/></linearGradient>
 <pattern id="strokes" width="4" height="6" patternTransform="rotate(35)" patternUnits="userSpaceOnUse"><path d="M0 0V6" stroke="var(--graph)" opacity=".55" stroke-width="1.3"/></pattern>
 <linearGradient id="fade" x2="0" y2="1"><stop stop-color="white"/><stop offset="1" stop-color="white" stop-opacity="0"/></linearGradient>
 <mask id="soft"><path d="${area}" fill="url(#fade)"/></mask></defs>
 <g stroke="none" fill="var(--gold)">${seq}<path d="M42 23l1.2 6L48 30l-4.8 1-1.2 6-1.2-6-4.8-1 4.8-1ZM138 10l.8 4 3 .8-3 .8-.8 4-.8-4-3-.8 3-.8Z"/></g>
 <path d="M12 141H344" stroke="var(--rule)" stroke-width=".9"/>
 ${dates.map(d=>`<path d="M${x(d)} 137v7" stroke="var(--leader)" stroke-width="1"/><text x="${x(d)}" y="161" text-anchor="middle" fill="var(--body)" stroke="none">${d}</text>`).join('')}
 <path d="${area}" fill="url(#wash)" stroke="none"/><path d="${area}" fill="url(#strokes)" mask="url(#soft)" stroke="none"/>
 <path d="${last}" stroke="var(--bg)" stroke-width="4"/><path d="${last}" stroke="var(--accent)" stroke-width="1.7" stroke-dasharray="4 4"/>
 <path d="${line}" stroke="var(--ink)" stroke-width="2.2"/>
 <g id="marker"><line id="thread" x1="0" x2="0" stroke-width="1" stroke-dasharray="2 4" stroke="var(--gold)"/>
 <circle r="16" fill="var(--gold)" opacity=".12" stroke="none"/><circle r="11.5" fill="var(--bg)" stroke="var(--gold)" stroke-width=".75"/><circle r="8.5" stroke="var(--orb)" fill="var(--orb)" stroke-width="1"/>
 <path class="moon" d="M-2-8.24A8.5 8.5 0 0 1-2 8.24Q6 0-2-8.24Z" fill="var(--bg)" stroke="none"/></g>
 </svg><input id="scrub" aria-label="Compare spending through day" type="range" min="1" max="${end()}" value="${n}"></div>`
}
function pace(){
 holder('#pace',mast('Trends')+`<div class="inset">
 <div id="totals"></div>${chart()}
 <div class="key"><div>${short[m]} <b id="now"></b></div><div>${short[m-1]} <b id="prev"></b></div></div>
 <div id="drivers"></div></div>`);
 const slider=$('#scrub');
 function update(d){
  const a=rows(m,d),b=rows(m-1,d),cost=sum(a),prior=sum(b),gap=cost-prior;
  const max=Math.max(sum(rows(m)),sum(rows(m-1))),y=134-110*cost/max;
  $('#marker').setAttribute('transform','translate('+(18+(d-1)*320/(m===1?30:17))+' '+y+')');
  $('#thread').setAttribute('y2',141-y);
  $('#totals').innerHTML=`<div class="mono">${m===2&&d===18?'Month to date':range(m,d)} <span>·</span> vs ${range(m-1,d)}</div><div class="number">${fmt(Math.abs(gap))}<span>PKR ${gap<0?'less':gap?'more':'difference'}</span></div>`;
  $('#now').textContent=fmt(cost);$('#prev').textContent=fmt(prior);
  slider.setAttribute('aria-valuetext',range(m,d)+', '+fmt(cost)+' PKR compared with '+fmt(prior)+' PKR');
  $('#drivers').innerHTML=title('What changed',short[m-1]+' → '+short[m]) + catRows(a,b);
 }
 slider.oninput=()=>update(+slider.value);
 const reset=()=>{slider.value=end();update(end())};
 slider.onpointerdown=e=>{
  slider.setPointerCapture(e.pointerId);
  const drag=event=>{
   const b=slider.getBoundingClientRect(),d=Math.min(end(),Math.max(1,Math.round(1+(event.clientX-b.left)/b.width*(m===1?30:17))));
   slider.value=d;update(d)
  };
  drag(e);slider.onpointermove=drag;e.preventDefault()
 };
 slider.onlostpointercapture=()=>{slider.onpointermove=null;reset()};slider.onpointercancel=reset;slider.onblur=e=>{if(!e.relatedTarget?.closest('#drivers'))reset()};
 slider.onkeydown=e=>{if(e.key==='Escape')reset()};
 update(end())
}
function review(){
 const all=rows(m),a=all.filter(keep),b=rows(m-1),purchase=all.find(r=>r.label===special());
 const over=sum(a)-sum(b),without=sum(all)-purchase.paid-sum(b),item=m===2?'repair':'visit';
 const insight=m===2?'One repair accounts for the entire increase.':'A dental visit explains nearly half the increase.';
 const alternate=m===2?'Without the repair, spending fell slightly.':'Dining out drove most of the remaining increase.';
 const change= n=>fmt(Math.abs(n))+' PKR '+(n>0?'more':'less');
 const notes=m===2?[
 ['transport','One more ride','Five rides cost 4,270 PKR, up from 2,990 PKR for four.'],
 ['dining','Fewer meals out','You ate out six times instead of seven and spent 870 PKR less.']
 ]:[
 ['dining','Larger restaurant bills','The average meal rose from 1,036 to 1,294 PKR. You also ate out once more.'],
 ['groceries','More milk at a higher price','Two extra litres and a 10 PKR rise per litre added 600 PKR to groceries.']
 ];
 const noteRows=notes.map(([cat,headline,body])=>`<button class="story" data-cat="${cat}">${stampFor(cat)}<span>${headline}<small>${body}</small></span>${arrow}</button>`).join('');
 holder('#review',mast('Trends')+`<div class="landscape">
 <div class="mono">${omit?'Without the '+item:'vs '+range(m-1)}</div>
 <div class="number">${diff(over)}<span>PKR</span></div>
 <button class="link" data-inspect>${fmt(sum(a))} vs ${fmt(sum(b))} ${arrow}</button>
 </div>
 <div class="inset">
 <h3 class="headline">${omit?alternate:insight}</h3>
 <button data-purchase class="expense">${stampFor(purchase.cat)}<span>${purchase.label}<small>${purchase.day} ${names[m]} · ${cap(purchase.cat)}</small></span><strong>${fmt(purchase.paid)}</strong>${arrow}</button>
 <button id="omit" role="switch" aria-checked="${omit}">Set aside for comparison <span></span></button>
 <p class="explain">${omit?'Your journal still includes the '+fmt(purchase.paid)+' PKR '+item+'.':'Without it, spending would be '+change(without)+(m===2?' than at this point in November.':' than in October.')}</p>
 ${title('Elsewhere',short[m-1]+' → '+short[m])}
 ${noteRows}
 </div>`);
 $('#omit').onclick=()=>{const y=$('#review .page').scrollTop;omit=!omit;review();$('#review .page').scrollTop=y;$('#omit').focus({preventScroll:true})};
 $('[data-inspect]').onclick=()=>show($('#review'),'Comparison',entryList(a,b));
 $('[data-purchase]').onclick=()=>show($('#review'),cap(purchase.cat),entryList(all.filter(r=>r.cat===purchase.cat),b.filter(r=>r.cat===purchase.cat)));
}

Object.assign(plates,{
 Milk:['M14 4Q19 2.5 26 4V6L25 7V12C25 16 31 17 31 22V34Q31 38 20 38T9 34V22C9 17 15 16 15 12V7L14 6ZM15 6Q20 7 25 6M10 21Q19 22.8 30 21M10 33Q19 35 30 33M16 13Q20 14 24 13M7 37H14M27 37H35','M16 4v2m2-2v2m2-2v2m2-2v2m2-2v2M17 8V12M23 7V12M23 14Q23 16 27 20M25 16l4 4M16 15l-4 5M12 23v8M14 24v3M28 23v9m-2-9v9m-2-8v7M11 35q9 4 18 0M20 24Q14 31 20 31T20 24'],
 Bread:['M2 24Q1 14 17 9C33 5 38 15 38 20L37 27Q36 30 23 33L11 32Q2 32 2 24ZM2 22C4 12 21 12 22 24V32M4 24C4 13 19 14 20 24V31M8 12Q17 8 24 16M14 10Q23 6 30 15M21 9Q30 7 35 14M1 34H25L38 30','M22 25l15-6m-15 8 15-6m-15 8 15-6m-15 8 15-6m-12 6 11-4M8 21h1m6 1h1m-6 6 1-1m-5-3v1m10 3h1M4 28Q5 31 18 30M27 18l1-1m4 1h1'],
 Rice:['M2 19Q5 36 20 36T38 19C35 16 5 16 2 19ZM2 19Q20 25 38 19M12 35V37H28V35M5 18q0-4 4-4 0-4 5-4 0-3 5-3 4-3 7 2 5-1 6 5 3 0 3 4M7 38h25','M9 16l2-1m2-2 2 1m1-3 2-1m2 2-1 2m4-4 2 1m3 1-1 2m-4 0 2 1m4 0 2 2M6 22Q12 37 26 33M8 23l6 7m-2-6 7 8m-3-8 6 7m-2-7 5 6m-1-6 4 4m1-5 2 3'],
 Eggs:['M8 16C10 4 18 2 22 11Q30 6 35 18M14 22Q20 7 8 16M18 21Q25 11 32 22M5 18Q10 13 13 21M2 18L19 23L38 18L35 30L18 36L5 31ZM18 23L18 36M4 34L18 38L37 32M8 20L9 30M14 22L14 33M24 22L23 33M31 21L29 31','M11 14l3-5m0 5 3-5m8 5 2-3m-7 8 3-2M6 23l2 6m2-6 3 8m2-6 2 7m2 0 4-6m2 2 4-6m-3 8 3-4m2 3 4-8']
});
function seal(name){
 const marks=Array.from({length:60},(_,k)=>`<path d="M60 8v${k%5?2:4}" transform="rotate(${k*6} 60 60)"/>`).join('');
 return `<svg aria-hidden="true" viewBox="0 0 120 120" class="seal"><g stroke="var(--gold)" stroke-width=".85">
 <circle cx="60" cy="60" r="55"/><circle cx="60" cy="60" r="46"/><circle cx="60" cy="60" r="44" stroke-dasharray=".5 3"/>${marks}
 <path fill="var(--gold)" stroke="none" d="M34 28l1 5 4 1-4 1-1 5-1-5-4-1 4-1ZM88 40l1 4 3 1-3 1-1 4-1-4-3-1 3-1Z"/></g>
 <g transform="translate(23 21) scale(1.85)" stroke-width=".9"><path d="${plates[name][0]}"/><path d="${plates[name][1]}" stroke-width=".53"/></g>
 <g fill="var(--accent)" stroke="none"><circle cx="5" cy="60" r="2.7"/><circle cx="115" cy="60" r="2.7"/></g></svg>`
}
const unitLabel=(name,q)=>name==='Bread'&&q!==1?'loaves':stock[name][0];
const forProduct=(name,i)=>rows(i).filter(r=>r.label===name);
function price(){
 const [unit,prices]=stock[product],p=prices[m],old=prices[m-1];
 const a=forProduct(product,m),b=forProduct(product,m-1),q=sum(a,'qty'),q0=sum(b,'qty');
 const quantity=(q-q0)*old,rate=(p-old)*q,delta=sum(a)-sum(b);
 const units=fmt(Math.abs(q-q0))+' '+unitLabel(product,Math.abs(q-q0));
 const statement=quantity>0?`At ${names[m-1]} prices, the extra ${units} would cost ${fmt(quantity)} PKR.`:quantity<0?`Buying ${units} less saved ${fmt(-quantity)} PKR at ${names[m-1]} prices.`:'You bought the same amount.';
 const explainer=`The ${rate>0?'higher':'lower'} price ${rate>0?'added':'saved'} ${fmt(Math.abs(rate))} PKR.`;
 const siblings=Object.keys(stock).filter(k=>k!==product).map(k=>{
  const [unit,pr]=stock[k];
  return `<button class="row" data-product="${k}">${stampFor(k)}<span>${k}<small>${fmt(pr[m-1])} → ${fmt(pr[m])} per ${unit}</small></span><i></i><strong>${diff(pr[m]-pr[m-1])} <em>/ ${unit}</em></strong>${arrow}</button>`
 }).join('');
 const grid=(label,val,prev)=>`<div class="metric"><span>${label}</span><b>${prev}</b><b>${val}</b></div>`;
 holder('#prices',mast('Price book')+`<div class="inset">
 <button class="product" id="choose"><span><span class="mono">Groceries ${down}</span><span class="item">${product}</span><span class="unit">${fmt(p)} PKR / ${unit}</span></span>${seal(product)}</button>
 <div class="metric labels"><span>In PKR</span><b>${m===2?'1–18 ':''}${short[m-1]}</b><b>${m===2?'1–18 ':''}${short[m]}</b></div>
 ${grid('Price per '+unit,fmt(p),fmt(old))}${grid('Quantity',q+' '+unitLabel(product,q),q0+' '+unitLabel(product,q0))}
 ${grid('Total spent',fmt(sum(a)),fmt(sum(b)))}
 <div class="reason">${title('Why it changed',diff(delta)+' PKR')}<p>${statement} ${explainer}</p>
 <button class="link" id="receipts">View purchases ${arrow}</button></div>
 ${title('Other staples','Per unit · PKR')}${siblings}
 </div>`);
 $('#choose').onclick=()=>show($('#prices'),'Groceries',`<h3 class="choose-title">Choose an item</h3>${Object.keys(stock).map(k=>`<button class="row" data-product="${k}">${stampFor(k)}<span>${k}</span><i></i><strong>${stock[k][1][m]} / ${stock[k][0]}</strong>${arrow}</button>`).join('')}`);
 $('#receipts').onclick=()=>show($('#prices'),product,entryList(a,b));
}
function reflect(){
 const theme=document.documentElement.dataset.effective;
 for(const [k,val] of Object.entries({m,v,theme}))for(const b of $$('[data-'+k+']'))b.setAttribute('aria-pressed',String(b.dataset[k]===String(val)));
 $$('section').forEach((el,i)=>el.classList.toggle('visible',i===v));
}
function refresh(){pace();review();price();reflect()}
function period(value){m=+value;omit=false;refresh()}
document.addEventListener('change',e=>{if(e.target.matches('select'))period(e.target.value)});
document.addEventListener('keydown',e=>{if(e.key==='Escape')e.target.closest('article')?.querySelector('.back')?.click()});
document.addEventListener('click',e=>{
 const b=e.target.closest('button');if(!b)return;
 const data=b.dataset;
 if(data.theme){document.documentElement.dataset.effective=data.theme;reflect()}
 if(data.m)period(data.m);
 if(data.v){v=+data.v;reflect()}
 if(data.product){product=data.product;price();$('#choose').focus({preventScroll:true})}
 if(data.cat){
  const root=b.closest('article'),d=root.id==='pace'?+$('#scrub').value:end();
  const select=i=>rows(i,d).filter(r=>r.cat===data.cat);
  show(root,cap(data.cat),entryList(select(m),select(m-1),d))
 }
});
refresh()
