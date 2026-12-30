// Intelligence/v13_joint.py. The hold outcome has a reference logit of zero.
// All pairs compete with this outcome and with each other in the same softmax.
function v13Distribution(model, evidence, shortlist, signals) {
  const {tokens, z, reasons} = evidence
  const words = tokens.map(t => t.word), p = words.indexOf('#num')
  const gate = v12GateFeatures(words, p, signals)
  const offset = 35 + 25 * p
  const roles = Array.from({length: 8}, (_, k) => z[offset + 5 + k] + .5 * z[24 + k])
  for (const [name, values] of [['intent', softmax(z.slice(0, 10))], ['reason', reasons], ['role', softmax(roles)]]) {
    for (const [k, q] of values.entries()) gate[name + k] = q
  }
  gate.count = Math.min(shortlist.length, 16) / 16
  const common = v12Dot(model.gate, gate)
  const logits = [0]
  for (const [rank, c] of shortlist.entries()) {
    const {i, j} = c
    const f = v12SpanFeatures(words, p, c, rank)
    const surrounding = ['^', ...words.slice(0, i), '_', ...words.slice(j + 1), '$']
    const at = i + 1
    for (let size = 2; size <= 4; size++) {
      for (let k = Math.max(0, at - size + 1); k <= Math.min(at, surrounding.length - size); k++) {
        f['ctx:' + surrounding.slice(k, k + size).join(' ')] = .42
      }
    }
    for (const [name, edge, direction] of [['first', i, -1], ['last', j, 1]]) {
      const side = words[edge + direction] ?? '^'
      f[name + ':' + side + ' ' + words[edge]] = .35
      f[name + 'suffix:' + side + ' ' + Array.from(words[edge]).slice(-3).join('')] = .24
    }
    f.distance = Math.min(8, Math.abs(i - p), Math.abs(j - p)) / 8
    f.relative = v12Clipped(c.joint / Math.max(1e-9, signals.best))
    f.support = c.auxiliary
    f.jointPersonal = c.joint * signals.personal
    f.pointerEvent = c.pointer * signals.event
    logits.push(common + v12Dot(model.span, f))
  }
  return softmax(logits)
}

function v13Tester(base, v7, v8, v9, v10, old, previous, model) {
  const classify = v12Tester(base, v7, v8, v9, v10, old, previous)
  return text => {
    const {evidence, pairs, signals, ...before} = classify(text)
    const {hybrid12} = before
    const original = hybrid12.eventScore
    const cfg = model.ready
    const candidates = []
    let hold = 1
    if (pairs?.shortlist.length) {
      const shortlist = v12Shortlist(evidence.tokens, pairs.shortlist)
      const posterior = v13Distribution(model, evidence, shortlist, signals)
      hold = posterior[0]
      const factor = 1 - cfg.evidence + cfg.evidence * original
      for (const c of hybrid12.candidates) {
        const joint = posterior[c.rank + 1]
        const blend = (1 - cfg.weight) * c.score + cfg.weight * joint
        candidates.push({item: c.item, prior: c.score, joint, blend, score: blend * factor, rank: c.rank})
      }
      candidates.sort((a, b) => b.blend - a.blend || a.rank - b.rank)
    }
    const best = candidates[0]
    const readyScore = best?.score ?? 0
    const ready = readyScore >= cfg.cutoff
    const event = hybrid12.event || ready
    const eventScore = ready ? Math.max(model.event.cutoff, original) : original
    const spans = ready ? {
      item: {...best.item, score: readyScore}, paid: {...pairs.paid, score: readyScore}, bill: null
    } : event ? evidence.review : {item: null, paid: null, bill: null}
    const reason = expenseReason(event, ready, spans, evidence.reasons, v8.reasons.labels)
    const values = expenseValues(text, spans)
    const {eligible, ...shared} = hybrid12
    const hybrid13 = {...shared, ready, readyScore, event, eventScore, reason, spans, values, candidates,
                      originalEventScore: original, hold, override: ready && !hybrid12.event}
    return {...before, hybrid13}
  }
}
