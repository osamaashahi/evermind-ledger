// Intelligence/v10_network.py adds numeric context to the V9 token features.
// Keep IDs in feature order to preserve float32 accumulation in network.cpp.
function v10Features(text, tokens, vocab) {
  const chars = Array.from(text)
  const features = v9Features(text, tokens, vocab)
  for (const [i, {word, start, end}] of tokens.entries()) {
    const left = tokens[i - 1]?.word ?? '', right = tokens[i + 1]?.word ?? ''
    const {kind, ids} = features[i]
    const keys = []
    if (kind === 2) {
      const raw = chars.slice(start, end).join('')
      keys.push('digits:' + Math.min(6, end - start), 'punct:' + Number(/[.,]/.test(raw)),
                'left:' + left, 'right:' + right)
      if (left === '#cur' || right === '#cur') keys.push('money-symbol')
    } else if (kind === 1) {
      if (left === '#num') keys.push('after-num:' + word)
      if (right === '#num') keys.push('before-num:' + word)
    }
    for (const key of keys) if (Object.hasOwn(vocab, key)) ids.push(vocab[key])
  }
  return features
}

// The numerical role head is independent of the decision to report an expense.
function v10Roles(text, tokens, z, labels) {
  const chars = Array.from(text)
  const roles = []
  for (const [i, {word, start, end}] of tokens.entries()) {
    if (word !== '#num') continue
    const scores = softmax(labels.map((_, j) => z[32 + 13 * i + 5 + j] + .5 * z[24 + j]))
    const probabilities = Object.fromEntries(labels.map((name, j) => [name, scores[j]]))
    const score = Math.max(...scores)
    const label = labels[scores.indexOf(score)]
    roles.push({start, end, value: chars.slice(start, end).join(''), label, score, probabilities})
  }
  return roles
}

// Intelligence/v10_model.py. Each field competes with its own null span. A
// matching V9 vote is attached to a source interval, never to the number's value.
function v10Fields(tokens, features, z, roles, previous, config, rawItems) {
  function votes(key, spans, logits) {
    const target = previous[key]
    const weight = key === 'item' ? config.item : config.amount
    return softmax(logits).map((p, i) => {
      const span = spans[i]
      if (rawItems && key === 'item' && span) rawItems.set(span.start + ':' + span.end, p)
      const same = target?.start === span?.start && target?.end === span?.end
      return (1 - weight) * p + weight * Number(same)
    })
  }
  const numbers = [null, ...roles.map(({start, end}) => ({start, end}))]
  function bestAmounts(key, field) {
    const logits = [z[21 + field]]
    for (const [i, {kind}] of features.entries()) {
      if (kind === 2) logits.push(z[32 + 13 * i + 2 + field])
    }
    const evidence = roles.map(r => r.probabilities[key])
    const missing = 1 - Math.max(0, ...evidence)
    const mass = votes(key, numbers, logits).map((p, i) =>
      p * (.02 + (i ? evidence[i - 1] : missing)) ** config.role)
    const total = mass.reduce((a, b) => a + b, 0)
    return numbers.map((span, i) => ({span, score: mass[i] / total}))
      .sort((a, b) => b.score - a.score).slice(0, 2)
  }
  // Both lists reuse the same span objects. The two roles may share only null.
  const payments = bestAmounts('paid', 1), bills = bestAmounts('bill', 2)
  let highest = -1, selected
  for (const paid of payments) {
    for (const bill of bills) {
      if (paid.span && paid.span === bill.span) continue
      const score = paid.score * bill.score
      if (score > highest) {
        selected = {item: null, paid, bill}
        highest = score
      }
    }
  }
  const blocked = [selected.paid.span, selected.bill.span].filter(Boolean)
  const items = [null], logits = [z[21]]
  for (const [i, {start}] of tokens.entries()) {
    if (features[i].kind !== 1 && features[i].kind !== 2) continue
    let inside = 0, word = false
    for (let j = i; j < Math.min(i + 12, tokens.length); j++) {
      const kind = features[j].kind
      if (kind === 3) break
      if (kind === 1) word = true
      inside += z[32 + 13 * j + 2]
      if (!word || kind === 0) continue
      items.push({start, end: tokens[j].end})
      logits.push(z[32 + 13 * i] + z[32 + 13 * j + 1] + .5 * inside)
    }
  }
  // Normalize over every legal interval before excluding overlapping amounts.
  const scores = votes('item', items, logits)
  for (const [i, span] of items.entries()) {
    if (span && blocked.some(s => s.start < span.end && s.end > span.start)) continue
    if (!selected.item || scores[i] > selected.item.score) selected.item = {span, score: scores[i]}
  }
  const spans = {}
  for (const [key, {span, score}] of Object.entries(selected)) spans[key] = span && {...span, score}
  return spans
}

function roleTester(base, v7, v8, previous, model) {
  const classify = neuralTester(base, v7, v8, previous)
  const network = v9Ensemble(model, {layers: 3, sentence: 32, token: 13}, v10Features)
  return (text, includeEvidence = false) => {
    const {v9, evidence: {tokens, chosen, eligibility}} = classify(text, true)
    const {features, vector: z} = network(text, tokens)
    const roles = v10Roles(text, tokens, z, model.roles)
    const scores = expenseBlend(softmax(z.slice(0, 10)), v9.scores, model.intent)
    const winner = scores.indexOf(Math.max(...scores))
    const label = model.labels[winner]
    const decision = scores[winner] >= (winner === 0 ? model.intent.cutoff : .5) ? label : 'abstain'
    const weight = model.event.prior
    const eventScore = (1 - weight) * softmax(z.slice(10, 12))[1] + weight * v9.eventScore
    const event = eventScore >= model.event.cutoff
    // V11 also compares the pre-threshold selections of V9 and V10.
    const recent = event || includeEvidence ? v10Fields(tokens, features, z, roles, chosen, model.fields) : null
    const spans = event ? recent : {item: null, paid: null, bill: null}
    const reasons = softmax(z.slice(14, 21))
    let recentEligibility = 0
    if (recent?.item && recent.paid && !recent.bill && safeAmount(text)) {
      const [a, b, c, d] = model.ready.weights
      const certainty = Math.min(recent.item.score, recent.paid.score)
      const personal = roles.find(r => r.start === recent.paid.start).probabilities.paid
      const score = a * softmax(z.slice(12, 14))[1] + b * reasons[0] + c * personal + d * eligibility
      recentEligibility = score * (1 - model.ready.confidence * (1 - certainty))
    }
    const readyScore = event ? recentEligibility : 0
    const ready = readyScore >= model.ready.cutoff
    const reason = expenseReason(event, ready, spans, reasons, v8.reasons.labels)
    const values = expenseValues(text, spans)
    const result = {v9, v10: {top: label, label, decision, scores, event, eventScore,
                              ready, readyScore, reason, spans, values, roles}}
    if (includeEvidence) result.evidence = {tokens, chosen, eligibility, recent, recentEligibility}
    return result
  }
}
