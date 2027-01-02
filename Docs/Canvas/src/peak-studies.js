// Compact is the default. Behind totals is a separate design study.
const softPeaks=view==='peaks';
const mountainMark='<svg viewBox="0 0 28 22" aria-hidden="true">'+
 '<path d="M1.6 18.5h24.8M2.6 18 6 13l3.4-4.1 4.4 5.5M11 18l5.4-8.1 2.4-4.4 4 7.1 3 5.4"/>'+
 '<path class="hatch" d="M9.5 9.5 7.7 15l-2 3m4.5-6.7.9 3.4M18.9 6.2l-1 5.4-3.5 6.2m4.6-8.6 1.6 5 2 3.8m-4.2-4.9-1.1 4.6"/>'+
 '<circle class="sunMark" cx="11.5" cy="4.4" r="1.55" stroke-width=".6"/></svg>';
if(softPeaks){
 document.body.dataset.peaks=screen==='peaksBehind'?screen:'peaksLow';
 document.body.classList.add('peakStudy')
}
