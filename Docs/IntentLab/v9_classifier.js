function modelBytes(encoded) {
  if (Uint8Array.fromBase64) return Uint8Array.fromBase64(encoded)
  const raw = atob(encoded)
  const bytes = new Uint8Array(raw.length)
  for (let i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i)
  return bytes
}

// Intelligence/v9_network.py. Character features and offsets count code points.
function v9Features(text, tokens, vocab) {
  const chars = Array.from(text)
  const nums = tokens.flatMap(({word}, i) => word === '#num' ? [i] : [])
  return tokens.map(({word, start, end}, i) => {
    const kind = word === '#num' ? 2 : word === '#cur' ? 3 : Number(/^\p{L}/u.test(word))
    const keys = ['type:' + kind, 'w:' + word, 'n:' + Math.min(3, nums.length)]
    if (i < 2) keys.push('first:' + i)
    if (tokens.length - i <= 2) keys.push('end:' + (tokens.length - i))
    if (nums.length) {
      let gap = nums[0] - i
      for (const j of nums) if (Math.abs(j - i) < Math.abs(gap)) gap = j - i
      keys.push('gap:' + Math.max(-5, Math.min(5, gap)))
    }
    if (kind === 1) {
      const raw = chars.slice(start, end).join('')
      const upper = /\p{Uppercase}/u.test(raw) && !/[\p{Lowercase}\p{Lt}]/u.test(raw)
      const w = Array.from(word)
      keys.push('case:' + (upper ? 'upper' : /^\p{Uppercase}/u.test(raw) ? 'title' : 'lower'))
      keys.push('length:' + Math.min(w.length, 8))
      const padded = ['^', ...w, '$']
      for (let j = 0; j < Math.min(24, w.length); j++) keys.push('c:' + padded.slice(j, j + 3).join(''))
      if (w.length > 3) keys.push('s:' + w.slice(-3).join(''), 'p:' + w.slice(0, 3).join(''))
    }
    if (i && tokens[i - 1].end === start) keys.push('joined:left')
    if (i + 1 < tokens.length && tokens[i + 1].start === end) keys.push('joined:right')
    const ids = Array.from(new Set(keys)).filter(k => Object.hasOwn(vocab, k)).map(k => vocab[k])
    return {kind, ids}
  })
}

// Float32 tensor order matches V9/network.cpp. Round products before accumulating
// to match the reference executable's -ffp-contract=off arithmetic.
const v9Shape = {layers: 2, sentence: 24, token: 5}
function v9Network(vocab, encoded, {layers, sentence: G, token: L} = v9Shape) {
  const D = 40
  const second = (3 * D + 1) * D
  const global = layers * second, local = global + (2 * D + 1) * G, emb = local + (D + 1) * L
  const bytes = modelBytes(encoded)
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength)
  const weights = new Float32Array(emb + Object.keys(vocab).length * D)
  if (weights.byteLength !== bytes.byteLength) throw new Error('Invalid V9 weight count')
  for (let i = 0; i < weights.length; i++) weights[i] = view.getFloat32(i * 4, true)
  const f = Math.fround
  function add(out, factor, offset) {
    for (let j = 0; j < out.length; j++) out[j] += f(factor * weights[offset + j])
  }
  function convolve(input, base, stride) {
    return input.map((row, i) => {
      const bias = base + 3 * D * D
      const out = weights.slice(bias, bias + D)
      for (let side = -1; side <= 1; side++) {
        const x = input[i + side * stride]
        if (!x) continue
        for (let j = 0; j < D; j++) add(out, x[j], base + ((side + 1) * D + j) * D)
      }
      for (let j = 0; j < D; j++) out[j] = Math.tanh(f(out[j] + (base ? row[j] : 0)))
      return out
    })
  }
  return features => {
    const x = features.map(({ids}) => {
      const row = new Float32Array(D)
      const scale = f(1 / f(Math.sqrt(ids.length)))
      for (const id of ids) add(row, scale, emb + id * D)
      return row
    })
    let hidden = x
    for (let i = 0; i < layers; i++) hidden = convolve(hidden, i * second, 1 << i)
    const pooled = new Float32Array(2 * D)
    pooled.fill(-2, 0, D)
    const output = new Float32Array(G + L * hidden.length)
    for (const [i, h] of hidden.entries()) {
      const token = output.subarray(G + L * i, G + L * (i + 1))
      token.set(weights.subarray(local + D * L, emb))
      for (let j = 0; j < D; j++) {
        add(token, h[j], local + j * L)
        pooled[j] = Math.max(pooled[j], h[j])
        pooled[D + j] += f(h[j] / hidden.length)
      }
    }
    const sentence = output.subarray(0, G)
    sentence.set(weights.subarray(global + 2 * D * G, local))
    for (let j = 0; j < 2 * D; j++) add(sentence, pooled[j], global + j * G)
    return output
  }
}

// Average logits across seeds before applying a softmax or decoding a span.
function v9Ensemble(model, shape = v9Shape, encode = v9Features) {
  const networks = model.networks.map(encoded => v9Network(model.vocab, encoded, shape))
  return (text, tokens) => {
    const features = encode(text, tokens, model.vocab)
    const logits = Array(shape.sentence + shape.token * tokens.length).fill(0)
    for (const run of networks) {
      const result = run(features)
      for (let k = 0; k < logits.length; k++) logits[k] += result[k]
    }
    return {features, vector: logits.map(x => x / networks.length)}
  }
}

// Intelligence/v9_model.py. Each interval competes with a learned null option.
// V8 contributes a vote for the exact same source interval, including null.
function v9Fields(tokens, features, z, prior, config) {
  const options = {
    item: [{span: null, logit: z[21]}],
    paid: [{span: null, logit: z[22]}],
    bill: [{span: null, logit: z[23]}]
  }
  for (const [i, {start, end}] of tokens.entries()) {
    const base = 24 + 5 * i
    if (features[i].kind === 2) {
      const span = {start, end}
      options.paid.push({span, logit: z[base + 3]})
      options.bill.push({span, logit: z[base + 4]})
    }
    if (features[i].kind !== 1) continue
    let inside = 0
    for (let j = i; j < Math.min(i + 12, tokens.length); j++) {
      if (features[j].kind >= 2) break
      inside += z[24 + 5 * j + 2]
      if (features[j].kind === 1) {
        const span = {start, end: tokens[j].end}
        options.item.push({span, logit: z[base] + z[24 + 5 * j + 1] + .5 * inside})
      }
    }
  }
  function best(key, count) {
    const choices = options[key]
    const probabilities = softmax(choices.map(c => c.logit))
    const weight = key === 'item' ? config.item : config.amount
    const target = prior[key]
    const ranked = choices.map(({span}, i) => {
      const same = span?.start === target?.start && span?.end === target?.end
      return {span, score: (1 - weight) * probabilities[i] + weight * Number(same)}
    })
    return ranked.sort((a, b) => b.score - a.score).slice(0, count)
  }
  const payments = best('paid', 2), bills = best('bill', 2)
  const selected = {item: best('item', 1)[0]}
  let highest = -1
  for (const paid of payments) {
    for (const bill of bills) {
      // The same token cannot serve both roles. Null can serve either or both.
      if (paid.span && paid.span === bill.span) continue
      const score = paid.score * bill.score
      if (score > highest) {
        selected.paid = paid
        selected.bill = bill
        highest = score
      }
    }
  }
  const spans = {}
  for (const [key, {span, score}] of Object.entries(selected)) spans[key] = span && {...span, score}
  return spans
}

function neuralTester(base, previous, prior, model) {
  const classify = selectionTester(base, previous, prior)
  const network = v9Ensemble(model)
  const verify = specialistLogits({...model.check, labels: ['ready']}, v6Features)
  return (text, includeEvidence = false) => {
    const {v8, evidence} = classify(text, true)
    const tokens = v7Tokens(text)
    const {features, vector: z} = network(text, tokens)
    const scores = expenseBlend(softmax(z.slice(0, 10)), v8.scores, model.intent)
    const winner = scores.indexOf(Math.max(...scores))
    const label = prior.labels[winner]
    const threshold = winner === 0 ? model.intent.cutoff : .5
    const decision = scores[winner] >= threshold ? label : 'abstain'
    const weight = model.event.prior
    const eventScore = (1 - weight) * softmax(z.slice(10, 12))[1] + weight * v8.eventScore
    const event = eventScore >= model.event.cutoff
    const probabilities = softmax(z.slice(14, 21))
    // V10 consumes V9's selections and eligibility before its event threshold.
    const chosen = event || includeEvidence ? v9Fields(tokens, features, z, evidence.chosen, model.fields) : null
    const spans = event ? chosen : {item: null, paid: null, bill: null}
    let eligibility = 0
    if (chosen?.item && chosen.paid && !chosen.bill && safeAmount(text)) {
      const [a, b, c, d] = model.ready.weights
      const certainty = Math.min(chosen.item.score, chosen.paid.score)
      const logit = verify(text, evidence.single)[0]
      const verified = 1 / (1 + Math.exp(Math.max(-60, Math.min(60, -logit))))
      const score = a * softmax(z.slice(12, 14))[1] + b * probabilities[0] + c * evidence.outcomes[2] + d * verified
      eligibility = score * (1 - model.ready.confidence * (1 - certainty))
    }
    const readyScore = event ? eligibility : 0
    const ready = readyScore >= model.ready.cutoff
    const reason = expenseReason(event, ready, spans, probabilities, prior.reasons.labels)
    const values = expenseValues(text, spans)
    const v9 = {top: label, label, decision, scores, event, eventScore, ready, readyScore, reason, spans, values}
    const result = {v8: {...v8, top: v8.label}, v9}
    if (includeEvidence) result.evidence = {tokens, chosen, eligibility}
    return result
  }
}
