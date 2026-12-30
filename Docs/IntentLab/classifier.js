function classify(text){
 const tokens=(text.normalize('NFC').toLowerCase().replace(/’/g,"'").match(/[\p{L}\p{Nl}\p{No}]+(?:'[\p{L}\p{Nl}\p{No}]+)*|\p{Nd}+(?:[.,]\p{Nd}+)*|\?/gu)||[]).map(w=>/^\p{Nd}/u.test(w)?'#':w)
 const seq=['^',...tokens,'$'], f=new Map()
 for(const token of tokens){
   f.set('w:'+token,1)
   const pad=Array.from('^'+token+'$')
   for(let i=2;i<pad.length;i++)f.set('c:'+pad.slice(i-2,i+1).join(''),.35)
 }
 for(let d=1;d<=3;d++) for(let i=d;i<seq.length;i++)f.set((d===1?'b:':'s'+d+':')+seq[i-d]+' '+seq[i],d===1?1:.5)
 f.set('length:'+Math.min(tokens.length,6),.5)
 f.set('numbers:'+Math.min(tokens.filter(w=>w==='#').length,3),.5)
 const sums=model.bias.slice()
 for(const k of Array.from(f.keys()).sort()){
   const w=model.weights[k]
   if(w)w.forEach((v,i)=>sums[i]+=v*f.get(k))
 }
 const max=Math.max(...sums), ex=sums.map(v=>Math.exp(v-max)), total=ex.reduce((a,b)=>a+b,0)
 const scores=ex.map(v=>v/total), k=sums.indexOf(max), label=model.labels[k]
 return {scores,label,decision:scores[k]>=(k===0?model.cutoff:.5)?label:'abstain'}
}
