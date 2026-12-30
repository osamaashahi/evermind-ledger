const $ = id => document.getElementById(id)
const arms = ['v2', 'public', 'combined']
const names = {v2: 'V2', public: 'V3 public', combined: 'V3 combined'}
const label = {
  purchase: 'Purchase', question: 'Question', correction: 'Correction', quote: 'Quote',
  plan: 'Plan', other_payer: 'Other payer', refund: 'Refund', denial: 'Denial',
  clarify: 'Clarify', other: 'Other', abstain: 'Abstain'
}
const sets = {
  fresh: ['V2 synthetic messages', 'V2 regression', 'V2 was tested on these synthetic messages. Use this set to check for regressions.'],
  heldout: ['Held-out project owners', 'New · Purchases only', 'The publishing accounts were kept out of training. These software examples contain stated prices. They cannot measure precision or false referrals.'],
  banking: ['Banking messages', 'New · Nonpurchases only', 'NLU++ banking messages test whether a model mistakenly refers a nonpurchase. There are no purchases to measure recall.'],
  language: ['Public language examples', 'Prior diagnostic', 'Tatoeba and Common Voice sentences include purchases with and without prices. This sample was inspected before V3.'],
  answers: ['Stack Exchange answers', 'New · Purchases only', 'These excerpts largely cover travel. Some punctuation and currency marks were stripped upstream. Only purchase recall can be tested here.'],
  sentences: ['Additional Tatoeba sentences', 'New · Purchases only', 'These priced statements can share contributors with the earlier language sample. They only measure purchase recall.'],
  hardware: ['Hardware purchases', 'New · Purchases only', 'This very small set of published purchase descriptions is a spot check. One message can change the rate substantially.'],
  previous: ['Earlier synthetic tests', 'V2 regression', 'Previously inspected scenarios from the original experiment check for regressions across all ten intents.'],
  public: ['CLINC150 messages', 'V2 regression · Nonpurchases only', 'This earlier public sample only checks mistaken purchase referrals. It contains no completed purchases.'],
  regression: ['Ledger fixtures', 'V2 regression · Routing only', 'These fixtures distinguish purchases from other messages. The experiment does not assign a ten-way accuracy score here.']
}
const examples = [
  ['Paid', 'I spent 12 on a train ticket.'],
  ['Other payer', 'Maya paid 12 for my train ticket.'],
  ['Quote', 'The ticket office quoted me 12.'],
  ['Question', 'How much did I spend on trains?'],
  ['Unclear', 'I paid 12 for it.']
]
const number = n => n.toLocaleString('en-US')
const percent = x => x == null ? '—' : (100 * x).toFixed(1) + '%'
const cutoff = x => Number((100 * x).toFixed(2)) + '%'
const ratio = (n, d) => d ? n / d : null
const facts = m => [m.captured + m.missed, m.held + m.false]
const standard = Object.fromEntries(arms.map(k => [k, predictor(models[k])]))
const shared = Object.fromEntries(arms.map(k => [k, predictor({...models[k], cutoff: models.v2.cutoff})]))
let fixed = false

function caption(k) {
  return '<span class="model ' + k + '">' + names[k] + '</span>'
}

function delta(value, base, lower) {
  if (value == null || base == null) return ''
  const n = Number(((value - base) * 100).toFixed(1))
  if (n === 0) return '<span class="diff">Same</span>'
  const better = lower ? n < 0 : n > 0
  return '<span class="diff ' + (better ? 'good' : 'bad') + '">' +
    (n > 0 ? '+' : '−') + Math.abs(n).toFixed(1) + ' pp</span>'
}

function metric(heading, detail, values, lower = false) {
  const reference = ratio(...values[0])
  const cells = arms.map((k, i) => {
    const [n, total] = values[i]
    const rate = ratio(n, total)
    return '<div class="value ' + k + '">' + caption(k) +
      '<div class="numbers"><b>' + percent(rate) + '</b>' +
      (i ? delta(rate, reference, lower) : '') + '</div>' +
      '<div class="bar"><i style="width:' + (rate || 0) * 100 + '%"></i></div>' +
      '<small>' + (total ? number(n) + ' / ' + number(total) : 'No referrals') + '</small></div>'
  })
  return '<div class="row"><div class="measure"><strong>' + heading + '</strong><small>' +
    detail + '</small></div>' + cells.join('') + '</div>'
}

function refresh() {
  const id = $('group').value
  const data = measurements[id]
  const [positive, negative] = facts(data.v2)
  const n = positive + negative
  const mixed = positive && negative
  const runs = arms.map(k => fixed && k !== 'v2' ? data[k].fixed : data[k])
  $('kind').textContent = sets[id][1]
  $('counts').textContent = [number(n) + ' messages', positive && number(positive) + ' purchases',
    negative && number(negative) + ' other'].filter(Boolean).join('  ·  ')
  $('note').textContent = sets[id][2]
  const columns = arms.map((k, i) => '<div>' + caption(k) +
    '<small>' + cutoff(runs[i].cutoff) + ' threshold</small></div>')
  const rows = ['<div class="row labels"><b>Measure</b>' + columns.join('') + '</div>']
  if (mixed && 'correct' in data.v2) rows.push(metric('Intent accuracy', 'Top label matches, before thresholds',
    arms.map(k => [data[k].correct, n])))
  if (positive) rows.push(metric('Purchase recall', 'Purchases referred for verification',
    runs.map(r => [r.captured, positive])))
  if (mixed) rows.push(metric('Purchase precision', 'Referrals that are purchases',
    runs.map(r => [r.captured, r.captured + r.false])))
  if (negative) rows.push(metric('False referral rate', 'Other messages sent for verification · Lower is better',
    runs.map(r => [r.false, negative]), true))
  $('table').innerHTML = rows.join('')
  const thresholds = runs.map((r, i) => names[arms[i]] + ' ' + cutoff(r.cutoff)).join(' · ')
  $('caption').textContent = 'Changes are in percentage points (pp) from V2. ' + thresholds + '.'
  $('paired').hidden = fixed
  if (!fixed) {
    $('changes').innerHTML = arms.slice(1).map(k => {
      const {purchases, holds} = data[k].changes
      const lines = []
      if (positive) lines.push(purchases.corrected + ' newly found purchases and ' +
        purchases.regressed + ' purchases missed that V2 found.')
      if (negative) lines.push(holds.corrected + ' false referrals prevented and ' +
        holds.regressed + ' new false referrals.')
      return '<p>' + caption(k) + ' ' + lines.join(' ') + '</p>'
    }).join('') + '<p>Abstentions across this set &nbsp; ' +
      arms.map(k => names[k] + ' ' + number(data[k].abstain)).join(' · ') + '</p>'
  }
  $('legend').textContent = 'Bars show purchase scores. The marker shows ' +
    (fixed ? 'the common ' + cutoff(models.v2.cutoff) + ' threshold.' : 'each model’s selected threshold.')
  test()
}

function test() {
  const text = $('phrase').value.trim()
  const predictions = text ? arms.map(k => (fixed ? shared : standard)[k](text)) : []
  $('outputs').innerHTML = arms.map((k, i) => {
    const p = predictions[i]
    const limit = fixed ? models.v2.cutoff : models[k].cutoff
    const decision = p ? label[p.decision] : 'Enter a message'
    const score = p ? p.scores[0] : null
    const best = p ? 'Top label · ' + label[p.label] + ' ' + percent(Math.max(...p.scores)) : 'Waiting for input'
    return '<div class="output ' + k + '">' + caption(k) +
      '<strong class="decision">' + decision + '</strong><small>' + best + '</small>' +
      '<div class="bar"><i style="width:' + (score || 0) * 100 + '%"></i><span style="left:' +
      limit * 100 + '%"></span></div><small>Purchase ' + percent(score) +
      ' &nbsp; / &nbsp; Cutoff ' + cutoff(limit) + '</small></div>'
  }).join('')
  $('scores').hidden = !text
  const headings = ['Intent', 'V2', 'V3 <span>public</span>', 'V3 <span>combined</span>'].map(s => '<th scope="col">' + s + '</th>')
  $('scoreboard').innerHTML = text ? '<table><thead><tr>' + headings.join('') +
    '</tr></thead><tbody>' + models.v2.labels.map((intent, index) => {
      const cols = predictions.map(p => '<td>' + percent(p.scores[index]) + '</td>')
      return '<tr><th scope="row">' + label[intent] + '</th>' + cols.join('') + '</tr>'
    }).join('') + '</tbody></table>' : ''
  Array.from($('samples').children).forEach((button, i) =>
    button.setAttribute('aria-pressed', String(text === examples[i][1])))
}

function init() {
  for (const [key, [title]] of Object.entries(sets)) {
    const [p, n] = facts(measurements[key].v2)
    $('group').add(new Option(title + ' · ' + number(p + n), key))
  }
  $('group').addEventListener('change', refresh)
  $('fixed').textContent = 'All at ' + cutoff(models.v2.cutoff)
  for (const id of ['selected', 'fixed']) {
    $(id).addEventListener('click', () => {
      fixed = id === 'fixed'
      $('fixed').setAttribute('aria-pressed', String(fixed))
      $('selected').setAttribute('aria-pressed', String(!fixed))
      refresh()
    })
  }
  for (const [title, sample] of examples) {
    const button = document.createElement('button')
    button.textContent = title
    button.addEventListener('click', () => { $('phrase').value = sample; test() })
    $('samples').append(button)
  }
  $('phrase').addEventListener('input', test)
  const {base, publicPurchases, syntheticMessages, development} = training
  const descriptions = [
    [base, 'Original training mix of expansions, synthetic messages and selected CLINC150 examples.'],
    [base + publicPurchases, 'V2 training data plus ' + number(publicPurchases) + ' priced examples from public software projects.'],
    [base + publicPurchases + syntheticMessages, 'V3 public training data plus ' + number(syntheticMessages) + ' AI-written messages in contrast pairs.']
  ]
  $('training').innerHTML = arms.map((k, i) => '<div>' + caption(k) + '<strong>' +
    number(descriptions[i][0]) + ' messages</strong><p>' + descriptions[i][1] + '</p></div>').join('')
  $('selection').textContent = 'Training used the same ten labels and word and character features. The V3 purchase thresholds were chosen on ' +
    number(development) + ' development messages. Use the shared threshold to see how much of the difference comes from the fitted models. Other intents use a 50% threshold.'
  refresh()
}
init()
