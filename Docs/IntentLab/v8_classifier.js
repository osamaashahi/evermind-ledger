// Intelligence/v8_rank.py. Score a whole record, including absent fields.
function v8Rank(model, words, {item, paid, bill}) {
  const {i, j} = item
  const p = paid.i, b = bill.i
  const role = String(Number(p >= 0)) + Number(b >= 0)
  const at = pos => pos < 0 ? '^' : pos >= words.length ? '$' : words[pos]
  const f = {}
  f['role:' + role] = 1
  f['form:' + Number(i >= 0) + role] = .65
  for (const [key, span] of Object.entries({item, paid, bill})) {
    f['s:' + key] = Math.min(12, Math.max(-12, span.score)) * .24
  }

  if (i >= 0) {
    const left = at(i - 1), right = at(j + 1)
    f['len:' + (j - i)] = .6
    f['left:' + left] = .76
    f['right:' + right] = .76
    f['outer:' + left + ' ' + right] = .5
    f['start:' + at(i)] = .52
    f['end:' + at(j)] = .52
    f['before:' + at(i - 2) + ' ' + left] = .43
    f['after:' + right + ' ' + at(j + 2)] = .43
    f['place:' + Math.min(4, i) + ' ' + Math.min(4, words.length - j - 1)] = .42
    const strength = word => Object.hasOwn(model.vocab, word) ? model.vocab[word] : 0
    const inside = words.slice(i, j + 1).map(strength)
    f['mass:first'] = inside[0] * .4
    f['mass:last'] = inside[inside.length - 1] * .4
    f['mass:min'] = Math.min(...inside) * .4
    f['mass:mean'] = inside.reduce((a, x) => a + x, 0) / inside.length * .4
    f['mass:prev'] = strength(left) * .4
    f['mass:next'] = strength(right) * .4
    for (const [h, word] of words.entries()) {
      if (h < i || h > j) {
        f[(h < i ? 'past:' : 'future:') + word] = .36
      } else {
        f['inside:' + word] = .53
        f['endings:' + Array.from(word).slice(-3).join('')] = .34
        if (!/^\p{L}/u.test(word)) f.punct = 1
      }
    }
  }
  for (const [key, a, other] of [['p', p, b], ['b', b, p]]) {
    if (a < 0) continue
    f[key + 'L:' + at(a - 1)] = .68
    f[key + 'R:' + at(a + 1)] = .68
    f[key + 'order:' + Number(other >= 0) + ' ' + (a < other ? 'True' : 'False')] = .65
    for (const [h, word] of words.entries()) {
      if (h === a) continue
      f[key + (h < a ? 'pre:' : 'post:') + word] = .46
      if (Math.abs(h - a) <= 3) f[key + 'near:' + word] = .41
    }
    if (i < 0) continue
    const [left, right] = a < i ? [a, i] : [j, a]
    const mid = words.slice(left + 1, right)
    const prefix = key + (i < a ? '+' : '-')
    f[prefix + 'gap:' + Math.min(6, mid.length)] = .67
    f[prefix + 'link:' + mid.join(' ')] = .72
    for (const word of mid) f[prefix + 'between:' + word] = .52
    f[prefix + 'inner:' + at(left + 1) + ' ' + at(right - 1)] = .4
  }
  let score = 0
  for (const key of Object.keys(f).sort()) score += (model.weights[key] ?? 0) * f[key]
  return score
}

function v8Compatibility(reason, {item, paid, bill}) {
  let p = reason.mixed
  if (item.i < 0) p += reason.missing_item
  if (bill.i >= 0 || item.i < 0 || paid.i >= 0) p += reason.share
  if (item.i >= 0 && bill.i < 0) {
    p += paid.i >= 0 ? reason.clear : reason.missing_price + reason.rate + reason.estimate
  }
  return Math.log(.01 + p)
}

function v8Fields(model, text, reason) {
  const {tokens, words, candidates} = v7Spans(model.candidates, text, true)
  const {joint, context} = model.fields
  const absent = {i: -1, j: -1, score: 0}
  function shortlist(key, limit) {
    const ranked = candidates[key].sort((a, b) => b.score - a.score)
    return [absent, ...ranked.slice(0, limit)]
  }
  const items = shortlist('item', 6), payments = shortlist('paid', 2), bills = shortlist('bill', 2)
  const choices = [], logits = []
  for (const item of items) {
    for (const paid of payments) {
      for (const bill of bills) {
        if (paid.i >= 0 && paid.i === bill.i) continue
        const choice = {item, paid, bill}
        const delta = context * v8Compatibility(reason, choice)
        const initial = item.score + paid.score + bill.score
        const ranked = v8Rank(model.ranker, words, choice)
        choices.push(choice)
        logits.push((1 - joint) * (initial + delta) + joint * (ranked + delta))
      }
    }
  }
  const probabilities = softmax(logits)
  const selected = choices[logits.indexOf(Math.max(...logits))]
  const spans = {item: null, paid: null, bill: null}
  // All choices reuse the same candidate objects. Sum across records that
  // selected the same source interval, even if a different interval reads identically.
  for (const [key, candidate] of Object.entries(selected)) {
    if (candidate.i < 0) continue
    let score = 0
    for (const [k, choice] of choices.entries()) {
      if (choice[key] === candidate) score += probabilities[k]
    }
    spans[key] = {start: tokens[candidate.i].start, end: tokens[candidate.j].end, score}
  }
  return spans
}

// Intelligence/v8_model.py and v8_verify.py. Both models use the same unblended
// V6 evidence and the same single-number gate.
function selectionTester(base, previous, model) {
  const extract = extractionTester(base, previous)
  const verify = specialistLogits(model.verifier, v6Features, 3)
  const reasons = specialistLogits(model.reasons, v6Features)
  const n = model.labels.length

  return (text, includeEvidence = false) => {
    const {v6, v7, evidence} = extract(text, true)
    const {single, report, clear} = evidence
    const logits = verify(text, single)
    const outcomes = softmax(logits.slice(n))
    const scores = expenseBlend(v6.scores, softmax(logits.slice(0, n)), model.intent)
    const winner = scores.indexOf(Math.max(...scores))
    const label = model.labels[winner]
    const decision = scores[winner] >= (winner === 0 ? model.intent.cutoff : .5) ? label : 'abstain'
    const [x, y, z] = model.event.weights
    const eventScore = x * v6.eventScore + y * report + z * (1 - outcomes[0])
    const event = eventScore >= model.event.cutoff
    const probabilities = softmax(reasons(text, single))
    const why = Object.fromEntries(model.reasons.labels.map((key, k) => [key, probabilities[k]]))
    // V9 consumes the selected spans before V8 applies its own event threshold.
    const chosen = event || includeEvidence ? v8Fields(model, text, why) : null
    const spans = event ? chosen : {item: null, paid: null, bill: null}
    let readyScore = 0
    if (event && single && spans.item && spans.paid && !spans.bill) {
      const [a, b, c, d] = model.ready.weights
      const certainty = Math.min(spans.item.score, spans.paid.score)
      readyScore = (a * v6.readyScore + b * outcomes[2] + c * why.clear + d * clear) *
                   (1 - model.ready.confidence * (1 - certainty))
    }
    const ready = readyScore >= model.ready.cutoff
    const reason = expenseReason(event, ready, spans, probabilities, model.reasons.labels)
    const values = expenseValues(text, spans)
    const result = {v7, v8: {label, decision, scores, eventScore, event, readyScore, ready, reason, spans, values}}
    if (includeEvidence) result.evidence = {single, chosen, outcomes, probabilities}
    return result
  }
}
