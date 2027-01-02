"""Build the offline canvas, Trends and optional ring gallery with the standard library."""
from pathlib import Path
import argparse
import base64
import hashlib
import json

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--check", action="store_true", help="Fail when the tracked canvas needs review or rebuilding")
parser.add_argument('--ring-gallery', type=Path, help='Also export the interactive ring comparison')
parser.add_argument('--etched-sizes', action='store_true', help='Compare smaller Etched rings in the gallery')
parser.add_argument('--peaks-gallery', type=Path, help='Export Twin peaks color, layout and control studies')
parser.add_argument('--category-gallery', type=Path, help='Export the category Trends comparison')
args = parser.parse_args()

src=Path(__file__).resolve().parent
out=src.parent
def read(name): return (src/name).read_text()
def url(name):return 'data:image/png;base64,'+base64.b64encode((src/name).read_bytes()).decode()
def script(obj):return json.dumps(obj,ensure_ascii=False).replace('<',r'\u003c')
app = out.parents[1] / 'Evermind'
bin_art = (app/'Assets.xcassets/Etching-delete.imageset/Etching-delete.svg').read_text().strip()
bin_art=bin_art.replace('\n','').replace('#000000','currentColor')
journal=read('journal.html').replace('__BIN__',bin_art)
journal=journal.replace('/*SUNDIAL_PICKER_STYLE*/',read('sundial-picker.css')).replace('/*SUNDIAL_PICKER*/',read('sundial-picker.js'))
icons=journal[journal.index('const plates='):journal.index('function requestTrend(')]
base=journal.split('<style>')[1].split('#app{')[0]
fonts=base[:base.index(':root{')]
base=base[len(fonts):]
art=''.join(':root[data-effective='+x+']{--art:url('+url(x+'.png')+')}' for x in ['ink','paper'])
licenses='\n'.join(p.read_text() for p in sorted(src.glob('OFL*.txt')))
trendjs=read('trends.js')
trends=read('trends-shell.html').replace('/*base*/','__FONTS__'+base+'__ART__').replace('/*icons*/',icons).replace('/*css*/',read('trends.css')+read('compact.css')).replace('/*js*/',trendjs)
if not args.check:
    (out/'Sumrise-Trends-Compact.html').write_text(trends.replace('__FONTS__',fonts).replace('__ART__',art).replace('<!--LICENSES-->','<!--'+licenses+'-->'))
trends=trends.replace('new URLSearchParams(location.search)',"new URLSearchParams('__QUERY__')").replace('</style>',"""nav,.switch,footer,section>h2,section>p,main section{display:none!important}
main{display:block;max-width:none;margin:0;padding:0}
main section.visible{display:block!important}
article{height:100dvh;border-radius:0;box-shadow:none}
</style>""").replace('</script>',"""if(params.has('change'))$('#review .story').click();
if(params.has('rice')){product='Rice';price()}
if(params.has('receipts'))$('#receipts').click();
</script>""")
item_icons=trendjs[trendjs.index('Object.assign(plates,'):trendjs.index('function seal(')]
ref=read('reference.html').replace('__BIN__',bin_art).replace('/*base*/','__FONTS__'+base+'__ART__').replace('/*icons*/',icons+item_icons)
shared=trendjs[trendjs.index('const stock='):trendjs.index('const sum=')].replace('const db=','const ledgerData=')
journal=journal.replace(fonts,'__FONTS__').replace('/*ART*/','__ART__ #report{--scene-img:var(--art)}').replace("today='2027-01-02'","today='2026-12-18'").replace("selected='2026-12-29'","selected=opt.has('saved')?'2026-12-17':today").replace('let shown=4','let shown=5')
journal=journal[:journal.index('// Example week.')]+shared+"""
for(const key of Object.keys(db))if(key>='2026-10-01')db[key]=[];
const mapped=new Map();
ledgerData.forEach((list,i)=>list.forEach(r=>{
 const key='2026-'+(i+10)+'-'+String(r.day).padStart(2,'0');
 db[key].push([r.label,r.paid,r.qty?r.qty+' '+(r.label==='Bread'?'pcs':stock[r.label][0])+' · West Market':'']);
 mapped.set(r.label,r.cat)
}));
"""+journal[journal.index('const sum=rows=>'):]
journal=journal.replace('function classify(item){','function classify(item){if(mapped.has(item))return mapped.get(item);')
journal=journal.replace('</style>', read('ring-studies.css')+'</style>').replace('</script>',read('ring-studies.js')+'</script>')
journal=journal.replace('</script>', """const frame=opt.get('frame');
if(frame==='entries'){
 db[today]=[['Apples',480,'2 kg · West Market'],['Oranges',360,'12 pcs'],['Milk',920,'4 L · West Market'],
            ['Pocket money',740,''],['Eggs',null,'1 dozen · Free-range'],['Rice',1140,'3 kg · Basmati · Edited']];
 render(false)
}
if(frame==='pendingDay'){db[today].push(['Milk',null,'2 L']);render(false)}
if(frame==='date'||frame==='weeks')$('#date').click();
const ringStudyFrame=/Ring(Only)?$/.test(frame);
if(ringStudyFrame||['groups','fold','categoryChart','chartDetail'].includes(frame))$('#groupByCategory').click();
if(['categoryChart','fold'].includes(frame))$('#categoryChartToggle').click();
if(frame==='chartDetail')$('.grouped:nth-of-type(2)').open=true;
if(frame==='fold')$('.grouped').open=true;
if(frame==='compose'){
 if(window.frameElement?.inert){showExpenseDate();$('.compose').classList.add('focused')}
 else $('#entryText').focus()
}
if(frame==='swipe'||frame==='armed'){
 const target=$('.swipe');
 reveal(target,frame==='armed'?target.offsetWidth*0.74:76);
}
if(frame==='dial'||frame==='dialHold')sundialPicker.open();
if(frame==='dialHold')sundialPicker.preview(2);
if(frame==='crossWeek'){selected='2026-01-01';lastVisible=monday(selected);render(false)}
if(frame==='periodExpenses')$('#total').click();
if(frame==='menu')$('#menu').click();
if(frame==='weekReport'||frame==='yearReport'){trendInterval=frame==='weekReport'?'weekly':'yearly';compare()}
if(frame==='closed'){shown=4;compare()}
if(frame==='scope')scopePicker();
if(frame==='weeklyGroceries'){trendInterval='weekly';filter='groceries';compare()}
if(['groceries','item','purchases'].includes(frame)){filter='groceries';if(frame!=='groceries')item='Milk';compare();if(frame==='purchases')$('#open-rows').click()}
if(frame==='ask'){ask();$('#term').value='Milk';}
</script>""")
concepts=read('concepts.html').replace('_BASE_','__FONTS__'+base).replace('_ICONS_',icons).replace('_DATA_',trendjs[trendjs.index('const stock='):trendjs.index('const mast=')])
category=(read('category-trends.html').replace('/*BASE*/','__FONTS__'+base)
          .replace('/*PEAK_STYLES*/',read('peak-studies.css'))
          .replace('/*PEAK_CONTROLS*/',read('peak-studies.js')))
for destination,study in [(args.category_gallery,'category'),(args.peaks_gallery,'peaks')]:
    if not destination:
        continue
    gallery=(read('category-comparison.html').replace('/*FONTS*/',fonts)
             .replace('__STUDY__',study)
             .replace('__SOURCE__',script(category.replace('__FONTS__',fonts))))
    destination.write_text(gallery+'\n<!--'+licenses+'-->')
assets=dict(category=category,fonts=fonts,art=art,journal=journal,ref=ref,trends=trends,concepts=concepts)
manifest=json.loads(read('flows.json'))
if args.ring_gallery:
    options=[items for name,_,items in manifest if name.startswith('Rings · ')]
    if args.etched_sizes:
        soft,earlier,ash=next(items for name,_,items in manifest if name=='Etched · size and color')
        options=[[soft,earlier],[ash,earlier]]
    gallery=(read('ring-gallery.html').replace('/*FONTS*/',fonts).replace('__OPTIONS__',script(options))
             .replace('__JOURNAL__',script(journal.replace('__FONTS__',fonts).replace('__ART__',''))))
    args.ring_gallery.write_text(gallery+'\n<!--'+licenses+'-->')
html=read('shell.html').replace('/*CSS*/',read('canvas.css')).replace('/*MAIN*/',read('canvas.js')).replace('/*FLOWS*/',script(manifest)).replace('/*ASSETS*/',script(assets)).replace('<!--LICENSES-->','<!--'+licenses+'-->')
# A visible change can come from any SwiftUI file, including a new screen.
# Review its linked examples before rebuilding and committing this manifest.
inputs = [*app.glob('Interface/**/*.swift'), *app.glob('Assets.xcassets/Etching-*/**/*.svg'),
          app/'EvermindApp.swift', app/'Core/Daybook.swift', app/'Core/EntryHistoryPresentation.swift', app/'Core/LedgerQuantity.swift', app/'Core/JournalReview.swift', app/'Core/SpendingTrends.swift',
          app/'Core/DaybookRidge.swift', app/'Core/AlpineProfile.swift', app/'Core/ExpenseCategory.swift']
review = out / 'screen-sources.json'
canvas = out / 'Sumrise-Canvas.html'
if app.is_dir():
    current = {str(p.relative_to(app)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(inputs)}
    current['../SumriseWidget/SumriseWidget.swift'] = hashlib.sha256((app.parent/'SumriseWidget/SumriseWidget.swift').read_bytes()).hexdigest()
    if args.check:
        saved = json.loads(review.read_text())
        changed = sorted(k for k in current.keys() | saved.keys() if current.get(k) != saved.get(k))
        if changed:
            raise SystemExit("Review these screens in Docs/Canvas and rebuild with python3 Docs/Canvas/src/build.py:\n" +
                             "\n".join(changed))
    else:
        review.write_text(json.dumps(current, indent=2) + "\n")
if args.check:
    if not canvas.is_file() or canvas.read_text() != html:
        raise SystemExit("The offline canvas is stale. Run python3 Docs/Canvas/src/build.py")
else:
    canvas.write_text(html)
print(len(manifest),'flows,',sum(len(f[2]) for f in manifest),'frames')
