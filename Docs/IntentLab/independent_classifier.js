// Browser inference for the frozen independent model. All state belongs to this predictor.
function independentPredictor(model) {
  const labels = ['purchase', 'question', 'correction', 'quote', 'plan',
    'other_payer', 'refund', 'denial', 'clarify', 'other']
  if (model.labels.length !== labels.length || labels.some((l, i) => model.labels[i] !== l)) {
    throw new Error('Model label order mismatch.')
  }
  const keep = new Set(model.keep_vocab)
  const pair = new Set([...model.pair_vocab, '<NUM>', '<CUR>', '?', '/', ',', "'s"])
  const contractions = new Set(["it's", "that's", "what's", "where's", "there's", "here's",
    "who's", "he's", "she's", "let's", "how's", "when's", "why's"])
  const contrast = new Set(['but', 'though', 'although', 'however', 'instead', 'except'])
  const separators = new Set([...contrast, ',', '.', '?', ';', '!', '-', 'yet', 'then'])
  const isWord = t => /^[a-z]/.test(t)

  // Python's Unicode word boundaries include letters, numbers and underscores.
  // Only the final token matcher is intentionally ASCII.
  function normalize(text) {
    const raw = text.normalize('NFKC')
    const currency = /\p{Sc}/u.test(raw)
    const s = raw.replace(/\p{Sc}/gu, ' <CUR> ').replace(/[‘’ʼ]/g, "'")
      .replace(/[“”]/g, '"').replace(/[–—]/g, ' - ')
    const midCap = (s.match(/[A-Za-z']+/g) || []).slice(1)
      .some(w => /^[A-Z]/.test(w) && w !== 'I' && !w.startsWith("I'"))
    const lower = s.toLowerCase()
    const decimal = /(?<![\p{L}\p{N}_])\p{Nd}+\.\p{Nd}+(?![\p{L}\p{N}_])/u.test(lower)
    const normalized = lower
      .replace(/(?<![\p{L}\p{N}_])(?:\p{Nd}{4}-\p{Nd}{1,2}-\p{Nd}{1,2}|\p{Nd}{1,2}[-/]\p{Nd}{1,2}[-/]\p{Nd}{2,4})(?![\p{L}\p{N}_])/gu, ' <DATE> ')
      .replace(/(?<![\p{L}\p{N}_])\p{Nd}{1,2}(?::\p{Nd}{2}(?:[\p{White_Space}\u001c-\u001f]*[ap]m)?|[ap]m)(?![\p{L}\p{N}_])/gu, ' <TIME> ')
      .replace(/(?<![\p{L}\p{N}_])\p{Nd}+(?:st|nd|rd|th)(?![\p{L}\p{N}_])/gu, ' <ORD> ')
      .replace(/(?<![\p{L}\p{N}_])(?:x\p{Nd}+|\p{Nd}+x)(?![\p{L}\p{N}_])/gu, ' <MULT> ')
      .replace(/(?<![\p{L}\p{N}_])\p{Nd}+(?:[.,]\p{Nd}+)?%/gu, ' <PCT> ')
      .replace(/\p{Nd}+(?:[.,]\p{Nd}+)*/gu, ' <NUM> ')
      .replace(/<(cur|date|time|ord|mult|pct|num)>/g, token => token.toUpperCase())
    const tokens = normalized.match(/<[A-Z_]+>|[a-z]+(?:'[a-z]+)?|[?!,./+#@:;()-]/g) || []
    const expanded = tokens.flatMap(t =>
      t.endsWith("'s") && !contractions.has(t) ? [t.slice(0, -2), "'s"] : [t])
    return {tokens, expanded, currency, decimal, midCap, allLower: lower === s}
  }

  function extract(text) {
    const {tokens, expanded, currency, decimal, midCap, allLower} = normalize(text)
    const views = new Map()
    function add(view, key) {
      if (!model.features[key] || !(model.view_weights[view] > 0)) return
      if (!views.has(view)) views.set(view, new Map())
      const counts = views.get(view)
      counts.set(key, (counts.get(key) || 0) + 1)
    }
    function phrases(seq, prefix, view) {
      for (let size = 2; size <= 3; size++) {
        for (let i = size; i <= seq.length; i++) {
          add(view || prefix + size, prefix + size + ':' + seq.slice(i - size, i).join('_'))
        }
      }
    }
    const bounded = ['<BOS>', ...expanded, '<EOS>']
    for (const t of expanded) add('w1', 'w1:' + t)
    phrases(bounded, 'w')
    for (let i = 2; i < bounded.length; i++) {
      add('skip', 's1:' + bounded[i - 2] + '__' + bounded[i])
      if (i >= 3) add('skip', 's2:' + bounded[i - 3] + '___' + bounded[i])
    }
    const slots = ['<BOS>']
    let slotCount = 0
    let afterSeparator = false
    const present = new Set()
    expanded.forEach((t, i) => {
      if (i < 2) add('pos', 'ps:' + t)
      if (i >= expanded.length - 2) add('pos', 'pe:' + t)
      if (expanded.length >= 4) add('pos', (i < Math.floor(expanded.length / 2) ? 'p0:' : 'p1:') + t)
      if (separators.has(t)) afterSeparator = true
      else if (afterSeparator) add('pos', 'ac:' + t)

      if (isWord(t) && !keep.has(t)) {
        slotCount++
        if (slots.at(-1) !== '<S>') slots.push('<S>')
      } else slots.push(t)
      if (pair.has(t)) present.add(t)
      else if (t.endsWith("n't")) present.add('<NEG>')
    })
    slots.push('<EOS>')
    phrases(slots, 't', 'slot')
    if (slots.length <= 8) add('slot', 'pat:' + slots.join('_'))
    if (!present.has('?')) present.add('<NOQ>')
    const unique = [...present].sort()
    for (let i = 0; i < unique.length; i++) {
      for (let j = i + 1; j < unique.length; j++) add('pair', 'pr:' + unique[i] + '&' + unique[j])
    }

    function grams(view, prefix, s) {
      for (let k = 3; k <= 5; k++) {
        for (let i = k; i <= s.length; i++) add(view, prefix + k + ':' + s.slice(i - k, i))
      }
    }
    const chars = tokens.filter(t => !t.startsWith('<') || t === '<NUM>' || t === '<CUR>')
      .map(t => t === '<NUM>' ? '#' : t === '<CUR>' ? '$' : t)
    grams('char', 'c', ' ' + chars.join(' ') + ' ')
    for (const t of expanded) if (isWord(t)) grams('char_wb', 'wb', '<' + t + '>')

    const numbers = tokens.filter(t => t === '<NUM>').length
    const words = tokens.filter(isWord).length
    const currencyNumber = tokens.some((t, i) => t === '<CUR>' && tokens[i + 1] === '<NUM>')
    add('struct', 'st:num=' + Math.min(numbers, 3))
    add('struct', 'st:w=' + (words <= 4 ? words : words <= 7 ? '5_7' : '8+'))
    add('struct', 'st:slot=' + Math.min(slotCount, 2))
    const flags = {
      has_cur: currency, has_dec: decimal, lower: allLower, mid_cap: midCap,
      end_q: tokens.at(-1) === '?', mid_q: tokens.slice(0, -1).includes('?'),
      slash: tokens.includes('/'), comma: tokens.includes(','),
      neg_contr: tokens.some(t => t.endsWith("n't")), poss: expanded.includes("'s"),
      start_num: tokens[0] === '<NUM>', end_num: tokens.at(-1) === '<NUM>',
      mult: tokens.includes('<MULT>'), date: tokens.includes('<DATE>'),
      time: tokens.includes('<TIME>'), ord: tokens.includes('<ORD>'),
      contrast: expanded.some(t => contrast.has(t)), cur_num: currencyNumber,
      num2_cur: numbers >= 2 && currencyNumber
    }
    for (const [key, active] of Object.entries(flags)) if (active) add('struct', 'st:' + key)
    return views
  }

  function roundScore(x) {
    x = Math.max(0, x)
    // Python rounds exact decimal ties to even. Binary64 ties here are odd multiples of 1/512.
    if (x * 512 % 4 === 1) return Math.floor(x * 1e8) / 1e8
    return Number(x.toFixed(8))
  }

  return function predict(text) {
    const views = extract(text)
    const logits = model.bias.slice()
    // Keep the reference summation order within and across normalized views.
    for (const view of [...views.keys()].sort()) {
      const counts = views.get(view)
      const weighted = []
      let norm2 = 0
      for (const key of [...counts.keys()].sort()) {
        const entry = model.features[key]
        const value = (1 + Math.log(counts.get(key))) * entry[0]
        weighted.push([entry, value])
        norm2 += value * value
      }
      if (norm2 <= 0) continue
      const scale = model.view_weights[view] / Math.sqrt(norm2)
      for (const [entry, value] of weighted) {
        const sv = value * scale
        for (let i = 0; i < logits.length; i++) logits[i] += entry[i + 1] * sv
      }
    }
    const max = Math.max(...logits)
    const exps = logits.map(v => Math.exp(v - max))
    const sum = values => values.reduce((a, b) => a + b, 0)
    const inv = 1 / sum(exps)
    const scores = exps.map(v => roundScore(v * inv))
    const top = () => scores.indexOf(Math.max(...scores))
    const first = top()
    scores[first] = roundScore(scores[first] + (1 - sum(scores)))
    const i = top()
    const label = labels[i]
    const threshold = i === 0 ? model.purchase_threshold : (model.other_threshold ?? 0.5)
    return {scores, label, decision: scores[i] >= threshold ? label : 'abstain'}
  }
}
