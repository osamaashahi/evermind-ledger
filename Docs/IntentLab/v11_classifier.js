// Intelligence/v11_verify.py scores only the text and the proposed item boundaries.
function v11Verify(weights, words, i, j) {
  const item = words.slice(i, j + 1)
  const masked = ['^', ...words.slice(0, i), '<item>', ...words.slice(j + 1), '$']
  const p = masked.indexOf('#num'), at = i + 1
  const f = Object.create(null)
  f.bias = 1
  f['length:' + Math.min(5, item.length)] = .55
  f['gap:' + Math.max(-5, Math.min(5, at - p))] = .65
  f['around:' + masked[at - 1] + ' ' + masked[at + 1]] = .85
  f['start:' + item[0]] = f['end:' + item.at(-1)] = .65
  for (const [seq, prefix, weight] of [[masked, 'm', .87], [words, 'w', .57]]) {
    for (let n = 1; n <= 3; n++) {
      for (let k = 0; k <= seq.length - n; k++) {
        f[prefix + n + ':' + seq.slice(k, k + n).join(' ')] = weight / Math.sqrt(n)
      }
    }
  }
  for (const word of item) {
    f['item:' + word] = .73
    f['suffix:' + Array.from(word).slice(-3).join('')] = .38
  }
  for (const [k, word] of masked.entries()) {
    if (k === at) continue
    const side = (k < at ? 'l' : 'r') + (k < p ? 'l' : 'r')
    f[side + ':' + word] = .58
    if (Math.abs(k - p) <= 3) f['price' + (k - p) + ':' + word] = .55
    if (Math.abs(k - at) <= 3) f['edge' + (k - at) + ':' + word] = .7
    const chars = Array.from(word)
    for (let q = 0; q <= chars.length - 3; q++) f['tri:' + chars.slice(q, q + 3).join('')] = .25
  }
  let total = 0
  for (const key of Object.keys(f).sort()) if (Object.hasOwn(weights, key)) total += weights[key] * f[key]
  return 1 / (1 + Math.exp(Math.max(-60, Math.min(60, -total))))
}

// A prior vote requires exact agreement on both source spans and no shared bill.
function v11Agreement(evidence, item, paid) {
  const agrees = spans => !spans.bill && spans.item?.start === item.start &&
    spans.item.end === item.end && spans.paid?.start === paid.start && spans.paid.end === paid.end
  return .6 * evidence.eligibility * Number(agrees(evidence.chosen)) +
         .4 * evidence.recentEligibility * Number(agrees(evidence.recent))
}

// Intelligence/v11_model.py. The competing outcomes are no expense, hold for
// review and each item span paired with the one eligible numeric payment.
function v11Pairs(model, evidence, features, z, roles, reasons, rawItems, limit = 5) {
  const {tokens} = evidence
  const words = tokens.map(t => t.word), price = words.indexOf('#num')
  const p = 35 + 25 * price
  const {start, end} = tokens[price]
  const paid = {start, end}
  const logits = z.slice(32, 34), pairs = []
  for (let i = 0; i < tokens.length; i++) {
    if (features[i].kind !== 1) continue
    const a = 35 + 25 * i
    let inside = 0
    for (let j = i; j < Math.min(tokens.length, i + 12); j++) {
      if (features[j].kind >= 2) break
      const b = 35 + 25 * j
      inside += z[b + 2]
      if (features[j].kind !== 1) continue
      let interaction = 0
      for (let k = 0; k < 4; k++) interaction += (z[a + 13 + k] + z[b + 17 + k]) * z[p + 21 + k]
      logits.push(z[34] + .5 * (z[a] + z[b + 1] + .5 * inside + z[p + 3]) + .25 * interaction)
      const item = {start: tokens[i].start, end: tokens[j].end}
      pairs.push({i, j, item})
    }
  }
  const probabilities = softmax(logits)
  const support = (softmax(z.slice(12, 14))[1] + reasons[0] + roles[0].probabilities.paid +
                   softmax([z[22], z[p + 3]])[1]) / 4
  for (const [k, pair] of pairs.entries()) {
    pair.joint = probabilities[2 + k]
    const pointer = rawItems.get(pair.item.start + ':' + pair.item.end)
    if (limit > 5) pair.pointer = pointer
    pair.auxiliary = support * pointer
    pair.mass = pair.joint + pair.auxiliary
  }
  // Form the shortlist before consulting the verifier or earlier models.
  const shortlist = pairs.sort((a, b) => b.mass - a.mass || b.i - a.i || b.j - a.j).slice(0, limit)
  const cfg = model.ready
  for (const pair of shortlist.slice(0, 5)) {
    const prior = v11Agreement(evidence, pair.item, paid)
    const neural = (1 - cfg.aux) * pair.joint + cfg.aux * pair.auxiliary
    const supported = (1 - cfg.prior) * neural + cfg.prior * prior
    pair.verified = v11Verify(model.verifier, words, pair.i, pair.j)
    pair.score = (1 - cfg.checker) * supported + cfg.checker * pair.verified
  }
  // V12 reranks additional pairs. The original five alone decide V11's result.
  const candidates = shortlist.slice(0, 5).sort((a, b) => b.score - a.score)
  const strongest = limit > 5 ? Math.max(0, ...pairs.map(pair => pair.pointer)) : 0
  return {none: probabilities[0], paid, candidates, shortlist, probabilities, strongest}
}

function jointTester(base, v7, v8, old, previous, model) {
  const classify = roleTester(base, v7, v8, old, previous)
  const network = v9Ensemble(model, {layers: 3, sentence: 35, token: 25}, v10Features)
  return (text, includeEvidence = false) => {
    const {v9, v10, evidence} = classify(text, true)
    const {tokens, chosen} = evidence
    const {features, vector: z} = network(text, tokens)
    const scores = expenseBlend(softmax(z.slice(0, 10)), v10.scores, model.intent)
    const winner = scores.indexOf(Math.max(...scores)), label = model.labels[winner]
    const decision = scores[winner] >= (winner === 0 ? model.intent.cutoff : .5) ? label : 'abstain'
    const reasons = softmax(z.slice(14, 21))
    // The first 32 global and 13 local logits retain V10's layout.
    const compact = z.slice(0, 32)
    for (let i = 35; i < z.length; i += 25) compact.push(...z.slice(i, i + 13))
    const roles = v10Roles(text, tokens, compact, previous.roles)
    const rawItems = new Map()
    const review = v10Fields(tokens, features, compact, roles, chosen, model.fields, rawItems)
    const pairs = safeAmount(text) ?
      v11Pairs(model, evidence, features, z, roles, reasons, rawItems, includeEvidence ? 32 : 5) : null
    let expense = softmax(z.slice(10, 12))[1]
    if (pairs) expense = .65 * expense + .35 * (1 - pairs.none)
    const eventScore = (1 - model.event.prior) * expense + model.event.prior * v10.eventScore
    const event = eventScore >= model.event.cutoff
    const candidates = pairs?.candidates ?? []
    const best = candidates[0]
    const readyScore = event && best ? best.score : 0
    const ready = readyScore >= model.ready.cutoff
    const spans = ready ? {
      item: {...best.item, score: readyScore}, paid: {...pairs.paid, score: readyScore}, bill: null
    } : event ? review : {item: null, paid: null, bill: null}
    const reason = expenseReason(event, ready, spans, reasons, v8.reasons.labels)
    const values = expenseValues(text, spans)
    const hybrid11 = {top: label, label, decision, scores, event, eventScore, ready, readyScore,
                      reason, spans, values, roles, candidates}
    const result = {v9, v10, hybrid11}
    if (includeEvidence) result.evidence = {...evidence, features, z, compact, rawItems, review, pairs, reasons}
    return result
  }
}
