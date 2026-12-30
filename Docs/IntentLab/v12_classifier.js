// Intelligence/v12_candidates.py. Permit a spaced list separator, then repeat
// the full format check without changing the digits or their source offsets.
function v12SafeAmount(text) {
  if (safeAmount(text)) return true
  const chars = Array.from(text)
  const space = c => c && /[\p{White_Space}\u001c-\u001f]/u.test(c)
  for (const [i, c] of chars.entries()) {
    if (!'-–—'.includes(c) || !space(chars[i - 1]) || !space(chars[i + 1])) continue
    let left = i - 1, right = i + 1
    while (space(chars[left])) left--
    while (space(chars[right])) right++
    if (left < 0 || right >= chars.length) continue
    const a = chars[left], b = chars[right]
    if ((/\p{L}/u.test(a) && /[\p{Nd}\p{Sc}]/u.test(b)) || (/\p{Nd}/u.test(a) && /\p{L}/u.test(b))) {
      if (safeAmount(chars.slice(0, i).join('') + ' ' + chars.slice(i + 1).join(''))) return true
    }
  }
  return false
}

// Keep V11's first five candidates. Give an item that ends just before
// a closing bracket a second, balanced option when the opening bracket is inside.
function v12Shortlist(tokens, pairs) {
  const closes = {')': '(', ']': '[', '}': '{'}
  const additions = []
  for (const pair of pairs) {
    const j = pair.j + 1
    const close = tokens[j]?.word
    if (!Object.hasOwn(closes, close)) continue
    let balance = 0
    for (let i = pair.i; i < j; i++) {
      balance += Number(tokens[i].word === closes[close]) - Number(tokens[i].word === close)
    }
    if (balance === 1) additions.push({...pair, j, item: {start: pair.item.start, end: tokens[j].end}})
  }
  return [...pairs.slice(0, Math.max(5, 32 - additions.length)), ...additions.slice(0, 27)]
}

function v12Clipped(p) {
  return Math.max(-1, Math.min(1, Math.log(Math.max(1e-8, p) / Math.max(1e-8, 1 - p)) / 6))
}

function v12GateFeatures(words, p, signals) {
  const f = Object.create(null)
  f.bias = 1
  f['len:' + Math.min(16, words.length)] = .35
  for (const [key, value] of Object.entries(signals)) {
    f['@' + key] = 2 * value - 1
    f['!' + key] = v12Clipped(value)
  }
  const seq = ['^', ...words, '$']
  for (const [k, word] of seq.entries()) {
    f['w:' + word] = .45
    f[(k <= p ? 'l:' : 'r:') + word] = .35
    if (Math.abs(k - 1 - p) <= 3) f['n' + (k - 1 - p) + ':' + word] = .38
    if (k) f['pair:' + seq[k - 1] + ' ' + word] = .38
    const chars = Array.from(word)
    for (let t = 0; t <= chars.length - 3; t++) f['ch:' + chars.slice(t, t + 3).join('')] = .16
  }
  return f
}

function v12SpanFeatures(words, p, pair, rank) {
  const {i, j, pointer, joint} = pair
  const left = words[i - 1] ?? '^', right = words[j + 1] ?? '$'
  const f = Object.create(null)
  f['@pointer'] = pointer
  f['@joint'] = joint
  f['!pointer'] = v12Clipped(pointer)
  f['!joint'] = v12Clipped(joint)
  f['order:' + Math.min(rank, 5)] = .55
  f['length:' + Math.min(j - i, 6)] = .65
  f['gap:' + Math.max(-6, Math.min(6, p - (p < i ? i : j)))] = .55
  f['left:' + left] = f['right:' + right] = .8
  f['around:' + left + ' ' + right] = .7
  f['start:' + words[i]] = f['end:' + words[j]] = .6
  for (let k = i; k <= j; k++) {
    f['in:' + words[k]] = .6
    f['suffix:' + Array.from(words[k]).slice(-3).join('')] = .22
  }
  if (i >= 2) f['l:' + words[i - 2]] = .45
  if (j + 2 < words.length) f['r:' + words[j + 2]] = .45
  return f
}

function v12Dot(weights, features) {
  let total = 0
  for (const key of Object.keys(features).sort()) {
    if (Object.hasOwn(weights, key)) total += features[key] * weights[key]
  }
  return total
}

// Reuse the frozen V11 logits. Both learned heads see only neural outputs and
// the text, independent of the older models' votes used later in the hybrid.
function v12Rescore(model, evidence, roles, pairs) {
  const {tokens, z, reasons} = evidence
  const words = tokens.map(t => t.word), p = words.indexOf('#num')
  const {probabilities, shortlist} = pairs
  const personal = roles[0].probabilities.paid
  const items = probabilities.slice(2)
  const event = .65 * softmax(z.slice(10, 12))[1] + .35 * (1 - pairs.none)
  const signals = {
    event, ready: softmax(z.slice(12, 14))[1], clear: reasons[0], personal,
    paid: softmax([z[22], z[35 + 25 * p + 3]])[1], bill: roles[0].probabilities.bill,
    none: pairs.none, review: probabilities[1], called: softmax(z.slice(0, 10))[0],
    mass: items.reduce((a, b) => a + b, 0), best: Math.max(...items),
    strongest: pairs.strongest
  }
  const gate = v12Dot(model.gate, v12GateFeatures(words, p, signals))
  const eligible = 1 / (1 + Math.exp(Math.max(-60, Math.min(60, -gate))))
  const ranking = softmax(shortlist.map((pair, rank) => v12Dot(model.rank, v12SpanFeatures(words, p, pair, rank))))
  return {eligible, ranking}
}

// Keep V11's purchase route and expense score frozen, even for newly supported
// list separators. Only the candidate payload and verification decision change.
function v12Tester(base, v7, v8, v9Model, v10Model, old, model) {
  const prior = jointTester(base, v7, v8, v9Model, v10Model, old)
  return text => {
    const {v9, v10, hybrid11, evidence} = prior(text, true)
    const {roles, event} = hybrid11
    const {features, z, reasons, rawItems, review} = evidence
    const pairs = evidence.pairs ?? (v12SafeAmount(text) ?
      v11Pairs(old, evidence, features, z, roles, reasons, rawItems, 32) : null)
    const candidates = []
    const cfg = model.ready
    let eligible = 0
    if (pairs?.shortlist.length) {
      const shortlist = v12Shortlist(evidence.tokens, pairs.shortlist)
      const verification = v12Rescore(model, evidence, roles, {...pairs, shortlist})
      eligible = verification.eligible
      for (const [rank, c] of shortlist.entries()) {
        const conditional = verification.ranking[rank]
        const verified = eligible * conditional
        const supported = (1 - cfg.prior) * c.joint + cfg.prior * v11Agreement(evidence, c.item, pairs.paid)
        const score = (1 - cfg.weight) * supported + cfg.weight * verified
        candidates.push({item: c.item, score, verified, conditional, joint: c.joint, rank})
      }
      candidates.sort((a, b) => b.score - a.score)
    }
    const best = candidates[0]
    const readyScore = event && best ? best.score : 0
    const ready = readyScore >= cfg.cutoff
    const spans = ready ? {
      item: {...best.item, score: readyScore}, paid: {...pairs.paid, score: readyScore}, bill: null
    } : event ? review : {item: null, paid: null, bill: null}
    const reason = expenseReason(event, ready, spans, reasons, v8.reasons.labels)
    const values = expenseValues(text, spans)
    const hybrid12 = {...hybrid11, ready, readyScore, reason, spans, values, candidates, eligible}
    return {v9, v10, hybrid11, hybrid12}
  }
}
