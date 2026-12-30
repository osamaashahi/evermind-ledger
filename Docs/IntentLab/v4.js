const $ = id => document.getElementById(id)
const arms = Object.keys(models)
const hasSubmission = arms.includes('independent')
const hasV5 = arms.includes('v5')
const displayOrder = hasV5 ? [...arms].reverse() : arms
const names = {v1: 'V1', v2: 'V2', public: 'V3 public', combined: 'V3 combined', v4: 'V4', v4b: 'V4B', independent: 'Independent',
  retrained: 'Retrained', v5: 'V5'}
const labels = {
  purchase: 'Purchase', question: 'Question', correction: 'Correction', quote: 'Quote',
  plan: 'Plan', other_payer: 'Other payer', refund: 'Refund', denial: 'Denial',
  clarify: 'Clarify', other: 'Other', abstain: 'Abstain'
}
const sets = {
  ...(hasV5 ? {
    unseen: ['Blind test · V5', 'These synthetic messages were kept separate until the V5 weights and threshold were frozen. This is the only new test for V5.'],
    priorAll: ['All prior tests', 'Historical benchmark plus the V4 and V4B blind tests, counted once each. These results were available before V5.'],
    priorIntents: ['Prior intent tests', 'The four mixed sets with full intent labels. These messages also appear in All prior tests.']
  } : {}),
  oldFixed: ['All previous tests', 'The target covers ten earlier sets, counted once each. This mix of messages differs from live traffic. Both blind tests are separate.'],
  blind: ['First blind test · V4', 'These AI-written messages were unseen for V4. Results were known when designing the V4B follow-up.'],
  followup: ['Second blind test · V4B', 'These AI-written messages were held out during training. They cannot show how well the models handle real expenses.'],
  fresh: ['V2 synthetic messages', 'V2 was tested on these synthetic messages. Use them to check for regressions.'],
  heldout: ['Held-out project owners', 'Software examples with prices come from publishing accounts held out of training.'],
  banking: ['Banking messages', 'NLU++ banking messages test whether a model refers a nonpurchase by mistake.'],
  language: ['Public language examples', 'These Tatoeba and Common Voice sentences include purchases with and without prices. They were inspected before V3.'],
  language_stated: ['Language · stated price', 'These purchases with a stated price are already part of the 800 public language examples.'],
  language_missing: ['Language · missing price', 'These purchases without a stated price are already part of the 800 public language examples.'],
  answers: ['Stack Exchange answers', 'These excerpts mainly cover travel. Some punctuation and currency marks were removed upstream.'],
  sentences: ['Additional Tatoeba sentences', 'These priced statements may share contributors with the earlier language sample.'],
  hardware: ['Hardware purchases', 'This small sample of published descriptions is a spot check. One message can change the rate substantially.'],
  previous: ['Earlier synthetic tests', 'Previously inspected scenarios cover all ten intents. The menu also lists four subsets of these messages.'],
  public: ['CLINC150 messages', 'These public messages were used in earlier evaluations to check mistaken purchase referrals.'],
  regression: ['Ledger fixtures', 'These fixtures distinguish purchases from other messages. They do not have ten-way intent labels.']
}
const subsets = {challenge: 'Challenge', mobile: 'Mobile', everyday: 'Everyday', pairs: 'Pairs'}
const examples = [
  ['Purchase', 'I paid 8 for parking.'],
  ['Other payer', 'Sam paid 8 for my parking.'],
  ['Plan', 'I’ll pay 8 for parking tomorrow.'],
  ['Question', 'How much did I spend on parking?'],
  ['Refund', 'I got an $8 refund for parking.'],
  ['Spending time', 'I spent the weekend at the beach.'],
  ['Unclear item', 'I bought two cartons for 30.']
]
// Each card caches only the latest input in memory. V5 reuses both base predictions.
function lastResult(predict) {
  let previous, result
  return text => {
    if (text !== previous) {
      result = predict(text)
      previous = text
    }
    return result
  }
}
const classifyMessage = {}
for (const k of arms) {
  let predict
  if (k === 'v5') predict = v5Predictor(models.v5, classifyMessage.v4b, classifyMessage.retrained)
  else if (k === 'independent' || k === 'retrained') predict = independentPredictor(models[k])
  else predict = predictor(models[k])
  classifyMessage[k] = lastResult(predict)
}
const compared = () => hasV5 ? [$('candidate').value, $('reference').value] : arms
const number = n => n.toLocaleString('en-US')
const threshold = k => Number((100 * models[k].cutoff).toFixed(2)) + '%'
const sizes = r => [r.captured + r.missed, r.false + r.held]

function percent(rate) {
  if (rate == null) return '—'
  if (rate > 0 && rate < 0.0005) return '&lt;0.1%'
  if (rate < 1 && rate > 0.9995) return '&gt;99.9%'
  return (100 * rate).toFixed(1) + '%'
}

function badge(k) {
  return '<span class="model ' + k + '">' + names[k] + '</span>'
}

function bar(score, marker) {
  const tick = marker == null ? '' : '<span style="left:' + (100 * marker) + '%"></span>'
  return '<div class="bar" aria-hidden="true"><i style="width:' + (100 * score) + '%"></i>' + tick + '</div>'
}

function comparison(title, current, base, asRate = false) {
  const diff = current - base
  let change = 'No change'
  let tone = ''
  if (diff !== 0) {
    tone = (asRate ? diff > 0 : diff < 0) ? 'good' : 'bad'
    const magnitude = Math.abs(diff)
    if (asRate) {
      const points = magnitude < 0.0005 ? '&lt;0.1' : (100 * magnitude).toFixed(1)
      change = points + ' pp ' + (diff > 0 ? 'higher' : 'lower')
    } else {
      change = number(magnitude) + (diff > 0 ? ' more' : ' fewer')
    }
  }
  const format = asRate ? percent : number
  return '<div><strong>' + title + '</strong><div class="numbers"><b>' + format(current) +
    '</b><span class="diff ' + tone + '">' + change + '</span></div><small>' + names[$('reference').value] + ' &nbsp; ' +
    format(base) + '</small></div>'
}

function metric(group, title, note, parts) {
  const cells = compared().map(k => {
    const [value, total, detail = ''] = parts(group[k])
    const fraction = total ? number(value) + ' / ' + number(total) + detail : 'No referrals'
    return '<td class="' + k + (k === $('candidate').value ? ' selected' : '') + '">' + badge(k) + '<b>' + percent(total ? value / total : null) +
      '</b>' + bar(total ? value / total : 0) + '<small>' + fraction + '</small></td>'
  })
  return '<tr><th scope="row">' + title + '<small>' + note + '</small></th>' + cells.join('') + '</tr>'
}

function overview(group, purchases, others) {
  const total = purchases + others
  const pair = (a, b) => '<div class="pair"><span>' + a + '</span><span>' + b + '</span></div>'
  const headings = [pair('True +', 'False +'), pair('Precision', 'Recall'), pair('Routing', 'Intent')]
  const rows = displayOrder.map(k => {
    const r = group[k]
    const precision = purchases && others && r.captured + r.false ? r.captured / (r.captured + r.false) : null
    const cells = [
      pair(number(r.captured), number(r.false)),
      pair(percent(precision), percent(purchases ? r.captured / purchases : null)),
      pair(percent((r.captured + r.held) / total), percent('correct' in r ? r.correct / total : null))
    ]
    const css = k === $('candidate').value ? 'candidate' : k === $('reference').value ? 'reference' : ''
    return '<tr class="' + css + '"><th scope="row">' + badge(k) + '</th><td>' +
      cells.join('</td><td>') + '</td></tr>'
  })
  $('overview').hidden = false
  $('overview').innerHTML = '<h3>All models</h3>' +
    '<table aria-label="All models"><thead><tr><th scope="col">Model</th><th scope="col">' +
    headings.join('</th><th scope="col">') + '</th></tr></thead><tbody>' + rows.join('') + '</tbody></table>' +
    '<small>True + and False + count correct and mistaken purchase referrals. Routing and Intent show accuracy. A dash marks unavailable measures.</small>' +
    '<h3>Selected models</h3>'
}

function refresh() {
  for (const key of ['candidate', 'reference']) $(key).dataset.last = $(key).value
  const key = $('group').value
  const group = measurements[key]
  const base = group[$('reference').value]
  const active = $('candidate').value
  const candidate = group[active]
  const [purchases, others] = sizes(candidate)
  const total = purchases + others
  $('counts').textContent = [number(total) + ' messages', number(purchases) + ' purchases',
    number(others) + ' others'].join('  ·  ')
  const context = sets[key] ? sets[key][1] :
    'This subset is already included in Earlier synthetic tests. Its messages are not additional observations.'
  const scope = !purchases ? ' Without purchases, recall and precision are unavailable.' :
    !others ? ' With only purchases, false referrals and precision cannot be evaluated.' : ''
  $('note').textContent = context + scope

  const changes = []
  const headers = compared().map(k => '<th scope="col">' + badge(k) + '<small>' + threshold(k) + ' threshold</small></th>')
  const rows = []
  if (others) {
    changes.push(comparison('False referrals', candidate.false, base.false))
    rows.push(metric(group, 'False referral rate', 'Other messages sent for verification', r => [r.false, others]))
  }
  if (purchases) {
    changes.push(comparison('Purchase recall', candidate.captured / purchases, base.captured / purchases, true))
    if (hasV5 && others && (candidate.captured + candidate.false) && (base.captured + base.false)) {
      const precision = r => r.captured / (r.captured + r.false)
      changes.push(comparison('Purchase precision', precision(candidate), precision(base), true))
    } else {
      changes.push(comparison('Missed purchases', candidate.missed, base.missed))
    }
    rows.push(metric(group, 'Purchase recall', 'Purchases sent for verification',
      r => [r.captured, purchases, ' · ' + number(r.missed) + ' missed']))
  }
  if (purchases && others) {
    rows.push(metric(group, 'Purchase precision', 'Referrals that are purchases',
      r => [r.captured, r.captured + r.false]))
  }
  if (hasV5) {
    rows.push(metric(group, 'Routing accuracy', 'Correct purchase or nonpurchase decisions',
      r => [r.captured + r.held, total]))
    overview(group, purchases, others)
  }
  if ('correct' in candidate) {
    rows.push(metric(group, 'Intent accuracy', 'Top label matches before thresholds', r => [r.correct, total]))
  }
  rows.push(metric(group, 'Abstention rate', 'Top score below its threshold', r => [r.abstain, total]))
  $('changes').innerHTML = changes.join('')
  $('table').innerHTML = '<table aria-label="Results by model"><thead><tr><th scope="col">Measure</th>' +
    headers.join('') + '</tr></thead><tbody>' + rows.join('') + '</tbody></table>'
  $('caption').textContent = 'Purchase thresholds · ' + compared().map(k => names[k] + ' ' + threshold(k)).join(' · ')
}

function test() {
  const text = $('phrase').value.trim()
  const predictions = text ? displayOrder.map(k => classifyMessage[k](text)) : []
  $('outputs').innerHTML = displayOrder.map((k, i) => {
    const p = predictions[i]
    const decision = p ? labels[p.decision] : '—'
    const score = p ? p.scores[0] : null
    const best = p ? 'Top label · ' + labels[p.label] + ' ' + percent(Math.max(...p.scores)) : 'Waiting for input'
    return '<div class="output ' + k + '">' + badge(k) + '<strong class="decision">' + decision +
      '</strong><small>' + best + '</small>' + bar(score, models[k].cutoff) +
      '<small>Purchase ' + percent(score) + ' &nbsp; / &nbsp; Cutoff ' + threshold(k) + '</small></div>'
  }).join('')
  $('scores').hidden = !text
  const headings = displayOrder.map(k => '<th scope="col">' + names[k].replace(/ (.*)/, ' <span>$1</span>') + '</th>')
  $('scoreboard').innerHTML = text ? '<table aria-label="Intent scores"><thead><tr><th scope="col">Intent</th>' +
    headings.join('') + '</tr></thead><tbody>' + models.v2.labels.map((intent, index) => {
      const values = predictions.map(p => '<td>' + percent(p.scores[index]) + '</td>')
      return '<tr><th scope="row">' + labels[intent] + '</th>' + values.join('') + '</tr>'
    }).join('') + '</tbody></table>' : ''
  Array.from($('samples').children).forEach((button, i) =>
    button.setAttribute('aria-pressed', String(text === examples[i][1])))
}

function init() {
  if (hasSubmission) {
    document.body.classList.add('submitted')
    $('independent-source').hidden = false
    $('finding').textContent = 'The independent model found 34 more purchases and made 59 more false referrals than V4B on the earlier benchmark. The public language sample accounts for 52 of those extra errors. On the second blind test, both made seven false referrals and V4B caught two more purchases.'
    sets.original = ['Original development', 'The independent model used these 398 messages to select the threshold. They are excluded from all test results.']
    sets.extra = ['Extra development', 'V4 used these cases for selection. They were withheld from the independent starter and are excluded from test results.']
  }
  if (hasV5) {
    document.body.classList.add('v5-lab')
    document.querySelectorAll('.v5-source').forEach(source => { source.hidden = false })
    sets.oldFixed = ['Historical benchmark', 'Ten earlier sets, excluding all blind tests. This is the benchmark for comparing false referrals and purchase recall with V4B.']
    sets.validation = ['V5 development', 'Separate synthetic messages used to choose the V5 combination and cutoff. All three development sets are excluded from test totals.']
    $('finding').textContent = 'Independent is the submitted classifier. Retrained uses the same architecture and cutoff on the 12,332 V4B training messages. V5 combines V4B and Retrained, then lowers the purchase score when a specialist favors a different intent.'
    $('compare-note').textContent = 'Compare precision and recall with the 98–99% goal on mixed sets. Routing accuracy measures the purchase decision. Intent accuracy checks the highest of ten scores before thresholds. Differences between rates use percentage points (pp).'
    $('limits').textContent = 'Only the V5 blind test was unseen during this round. All three blind tests are synthetic. Public and synthetic benchmarks cannot establish performance on real users’ messages. The subsets overlap the larger sets.'
  }
  for (const k of arms) {
    $('candidate').add(new Option(names[k], k))
    $('reference').add(new Option(names[k], k))
  }
  $('candidate').value = hasV5 ? 'v5' : hasSubmission ? 'independent' : 'v4'
  $('reference').value = hasSubmission ? 'v4b' : 'combined'
  for (const [key, [title]] of Object.entries(sets)) {
    const [p, n] = sizes(measurements[key].v4)
    $('group').add(new Option(title + ' · ' + number(p + n), key))
  }
  const list = document.createElement('optgroup')
  list.label = 'Subsets of earlier synthetic tests'
  for (const [key, title] of Object.entries(subsets)) {
    const [p, n] = sizes(measurements[key].v4)
    list.append(new Option(title + ' subset · ' + number(p + n), key))
  }
  $('group').append(list)
  $('group').addEventListener('change', refresh)
  // Switching to the other selector's model swaps the two sides.
  for (const [key, other] of [['candidate', 'reference'], ['reference', 'candidate']]) {
    $(key).addEventListener('change', () => {
      if ($(key).value === $(other).value) $(other).value = $(key).dataset.last
      refresh()
    })
  }
  for (const [title, sample] of examples) {
    const button = document.createElement('button')
    button.textContent = title
    button.addEventListener('click', () => {
      $('phrase').value = sample
      test()
    })
    $('samples').append(button)
  }
  $('phrase').value = examples[0][1]
  $('phrase').addEventListener('input', test)
  refresh()
  test()
}
init()
