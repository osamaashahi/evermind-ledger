// Intelligence/v7_spans.py. Match before normalizing to keep offsets in the original text.
function v7Tokens(text) {
  const pattern = /[\p{L}\p{Nl}\p{No}]+(?:['’\-][\p{L}\p{Nl}\p{No}]+)*|\p{Nd}+(?:[.,]\p{Nd}+)*|[^\p{White_Space}\u001c-\u001f]/gu
  const tokens = []
  let cursor = 0, end = 0
  for (const match of text.matchAll(pattern)) {
    const raw = match[0]
    // match.index counts UTF-16 units, but Python indexes Unicode code points.
    const start = end + Array.from(text.slice(cursor, match.index)).length
    end = start + Array.from(raw).length
    cursor = match.index + raw.length
    const word = /^\p{Nd}/u.test(raw) ? '#num' : /^\p{Sc}/u.test(raw) ? '#cur' :
      raw.normalize('NFKC').toLowerCase().replace(/’/g, "'")
    tokens.push({word, start, end})
  }
  return tokens
}

function v7Spans(model, text) {
  const tokens = v7Tokens(text)
  const words = tokens.map(t => t.word)
  const alpha = word => /^\p{L}/u.test(word)
  const shapes = words.map(w => Object.hasOwn(model.common, w) || !alpha(w) ? w : '*')
  const nums = words.flatMap((w, i) => w === '#num' ? [i] : [])
  const count = Math.min(3, nums.length)
  const at = (seq, i) => i < 0 ? '^' : i >= seq.length ? '$' : seq[i]

  function features(i, j, item) {
    const f = {bias: 1}
    const left = at(words, i - 1), right = at(words, j + 1)
    f['numbers:' + count] = .7
    f['around:' + left + ' ' + right] = .9
    f['first:' + Math.min(i, 4)] = .5
    f['last:' + Math.min(words.length - 1 - j, 4)] = .5
    for (const [sign, start, side] of [[-1, i, 'l'], [1, j, 'r']]) {
      const context = []
      for (const [k, value] of [1, .68, .43, .28].entries()) {
        const d = k + 1, p = start + sign * d
        f[side + d + ':' + at(words, p)] = value
        context.push(at(shapes, p))
        f[side + 's' + d + ':' + context.join(' ')] = .72
      }
      f[side + '2:' + at(words, start + sign) + ' ' + at(words, start + 2 * sign)] = .86
    }
    if (item) {
      f['len:' + (j - i)] = 1
      f['in:' + shapes.slice(i, j + 1).join(' ')] = .85
      f['open:' + words[i]] = .85
      f['close:' + words[j]] = .85
      f['openPair:' + left + ' ' + words[i]] = .72
      f['closePair:' + words[j] + ' ' + right] = .72
      f['edge:' + [at(shapes, i - 1), shapes[i], shapes[j], at(shapes, j + 1)].join(' ')] = .66
      for (let p = i; p <= j; p++) {
        const t = words[p], chars = Array.from(t)
        f['contains:' + t] = .85
        if (i < p && p < j) f['middle:' + t] = .58
        if (chars.length >= 3) f['suffix:' + chars.slice(-3).join('')] = .28
      }
      for (const n of nums) f['gap:' + Math.max(-5, Math.min(5, n - (n < i ? i : j)))] = .7
    } else {
      const k = nums.indexOf(i)
      f['order:' + count + ' ' + k] = 1
      f['pre:' + count + ' ' + left] = .72
      f['post:' + count + ' ' + right] = .72
      for (const [p, t] of words.entries()) {
        if (p === i) continue
        f[(p < i ? 'before:' : 'after:') + t] = .55
        if (nums.length > 1) f['slot' + k + ':' + t] = .44
        if (Math.abs(i - p) < 4) f['near:' + t] = .56
      }
    }
    return f
  }

  // Each field competes with a null answer. Keep the best non-null candidate
  // even if the null wins, so the frozen recipe can apply its own cutoff.
  function best(field, choices) {
    if (!choices.length) return null
    const weights = model[field].weights
    const logits = [0]
    for (const [i, j] of choices) {
      const f = features(i, j, field === 'item')
      let sum = 0
      for (const key of Object.keys(f).sort()) sum += (weights[key] ?? 0) * f[key]
      logits.push(sum)
    }
    const p = softmax(logits)
    const winner = p.indexOf(Math.max(...p.slice(1)), 1)
    const [i, j] = choices[winner - 1]
    return {start: tokens[i].start, end: tokens[j].end, score: p[winner], null: p[0]}
  }

  const items = [], numbers = nums.map(i => [i, i])
  for (const [i, word] of words.entries()) {
    if (!alpha(word)) continue
    for (let j = i; j < Math.min(words.length, i + 8); j++) {
      if (words[j] === '#num' || words[j] === '#cur') break
      if (alpha(words[j])) items.push([i, j])
    }
  }
  return {item: best('item', items), paid: best('paid', numbers), bill: best('bill', numbers)}
}

// Intelligence/v7_model.py. Reuse the existing V6 predictions without thresholding
// the intent vector before blending it with the V7 intent distribution.
function extractionTester(base, model) {
  const unused = () => ({scores: []}) // The builder checks for zero weight.
  const previous = v6Predictor(base, unused, unused)
  const heads = specialistLogits(model.heads, v6Features, 2)
  const reasons = specialistLogits(model.reasons, v6Features)
  const n = model.labels.length
  const sigmoid = x => 1 / (1 + Math.exp(Math.max(-60, Math.min(60, -x))))

  function blend(a, b) {
    const {method, weights: [u, v]} = model.intent
    if (!u) return b
    if (!v) return a
    if (method === 'linear') return a.map((x, i) => u * x + v * b[i])
    const log = x => Math.log(Math.max(x, 1e-10))
    return softmax(a.map((x, i) => u * log(x) + v * log(b[i])))
  }

  function select(text, event) {
    const spans = {item: null, paid: null, bill: null}
    if (!event) return spans
    for (const [field, span] of Object.entries(v7Spans(model.spans, text))) {
      if (span && span.score >= model.cutoffs[field]) spans[field] = span
    }
    const {paid, bill} = spans
    if (paid && bill && paid.start === bill.start) {
      spans[paid.score <= bill.score ? 'paid' : 'bill'] = null
    }
    return spans
  }

  function reasonFor(event, ready, spans, probabilities) {
    if (!event) return 'none'
    if (ready) return 'clear'
    if (spans.bill) return 'share'
    if (!spans.item) return 'missing_item'
    const winner = model.reasons.labels[probabilities.indexOf(Math.max(...probabilities))]
    if (['estimate', 'rate', 'share', 'mixed'].includes(winner)) return winner
    return spans.paid ? 'mixed' : 'missing_price'
  }

  return text => {
    const v6 = previous(text)
    const single = singleNumber(text)
    const logits = heads(text, single)
    const scores = blend(v6.scores, softmax(logits.slice(0, n)))
    const winner = scores.indexOf(Math.max(...scores))
    const label = model.labels[winner]
    const cutoff = winner === 0 ? model.intent.cutoff : .5
    const decision = scores[winner] >= cutoff ? label : 'abstain'
    const weight = model.event.weight
    const eventScore = (1 - weight) * v6.eventScore + weight * sigmoid(logits[n])
    const event = eventScore >= model.event.cutoff
    const spans = select(text, event)
    const probabilities = softmax(reasons(text, single))
    const [a, b, c] = model.ready.weights
    const readyScore = event && single && spans.item && spans.paid && !spans.bill ?
      a * v6.readyScore + b * sigmoid(logits[n + 1]) + c * probabilities[0] : 0
    const ready = readyScore >= model.ready.cutoff
    const reason = reasonFor(event, ready, spans, probabilities)
    const source = Array.from(text)
    const values = {}
    for (const [key, span] of Object.entries(spans)) {
      values[key] = span ? source.slice(span.start, span.end).join('') : ''
    }
    return {v6, v7: {label, decision, scores, eventScore, event, readyScore, ready, reason, spans, values}}
  }
}
