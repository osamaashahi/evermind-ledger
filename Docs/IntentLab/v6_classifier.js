// Browser equivalents of Intelligence/v6_model.py and v6_train.py.
function singleNumber(text) {
  const clean = text.normalize('NFKC')
  const matches = [...clean.matchAll(/\p{Nd}+(?:[.,]\p{Nd}+)*/gu)]
  if (matches.length !== 1 || !/\p{L}/u.test(clean)) return false
  const m = matches[0]
  // Python strips Unicode whitespace and the four ASCII record separators.
  const before = clean.slice(0, m.index)
  const after = clean.slice(m.index + m[0].length)
  return !/[-−+\/⁄][\p{White_Space}\u001c-\u001f]*$/u.test(before) &&
         !/^[\p{White_Space}\u001c-\u001f]*[%‰\/⁄]/u.test(after)
}

function v6Features(f, words, common, eligible) {
  const count = Math.min(3, words.filter(w => w === '#').length)
  f['digits:' + count] = .85
  f['number:' + Number(eligible)] = 1
  f['span:' + count + ':' + Math.min(12, words.length)] = .6
  let before = 0
  const seen = []
  for (const [i, word] of words.entries()) {
    if (word === '#') {
      before++
      continue
    }
    if (common.has(word)) {
      const side = String(Math.min(2, before)) + Math.min(2, Math.max(0, count - before))
      f['side:' + side + word] = .55
      for (const previous of seen.slice(-5)) f['order:' + previous + ' ' + word] = .4
      seen.push(word)
    }
    const padded = Array.from('^' + word + '$')
    if (padded.length >= 5) {
      for (let j = 2; j < padded.length; j++) f['c:' + padded.slice(j - 2, j + 1).join('')] = .31
    }
    if (/^\p{L}/u.test(word)) {
      for (const d of [1, 2]) {
        if (words[i - d] === '#') f['after' + d + ':' + word] = .42
        if (words[i + d] === '#') f['before' + d + ':' + word] = .42
      }
    }
  }
}

function v6Predictor(recipe, v4b, retrained) {
  const heads = specialistLogits(recipe.heads, v6Features, 2)
  const lexical = predictor(recipe.lexical)
  const multiview = independentPredictor(recipe.multiview)
  const n = recipe.labels.length
  const clarify = recipe.labels.indexOf('clarify')
  const sigmoid = value => 1 / (1 + Math.exp(Math.max(-60, Math.min(60, -value))))

  function blend(vectors) {
    const {method, weights} = recipe.intent
    const single = weights.indexOf(1)
    if (single !== -1) return vectors[single].slice()
    const pooled = Array(n).fill(0)
    weights.forEach((weight, i) => {
      if (!weight) return
      vectors[i].forEach((v, j) => {
        pooled[j] += weight * (method === 'linear' ? v : Math.log(Math.max(v, 1e-10)))
      })
    })
    return method === 'linear' ? pooled : softmax(pooled)
  }

  return function classify(text) {
    const eligible = singleNumber(text)
    const logits = heads(text, eligible)
    const scores = blend([v4b(text).scores, retrained(text).scores, lexical(text).scores,
      multiview(text).scores, softmax(logits.slice(0, n))])
    const winner = scores.indexOf(Math.max(...scores))
    const label = recipe.labels[winner]
    const threshold = winner === 0 ? recipe.intent.cutoff : .5
    const decision = scores[winner] >= threshold ? label : 'abstain'

    // A payment can be recognized even when the intent is clarify.
    const payment = scores[0] + recipe.event.clarify * scores[clarify]
    const eventScore = (1 - recipe.event.context) * sigmoid(logits[n]) + recipe.event.context * payment
    const event = eventScore >= recipe.event.cutoff
    const readyScore = event && eligible ?
      (1 - recipe.ready.context) * sigmoid(logits[n + 1]) + recipe.ready.context * scores[0] : 0
    const ready = readyScore >= recipe.ready.cutoff
    return {label, decision, scores, event, eventScore, ready, readyScore}
  }
}
