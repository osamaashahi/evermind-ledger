// Browser equivalent of Intelligence/v5_specialist.py. Keep scores in model.labels order.
function specialistLogits(model, extraFeatures, extraWidth = 0) {
  const common = new Set(Object.keys(model.common));

  function tokenize(text) {
    const normalized = text.normalize("NFKC").replace(/’/g, "'").replace(/\p{Sc}/gu, " ¤ ");
    // Python's [^\W\d_] includes letters and non-decimal numbers.
    const tokens = normalized.match(/[\p{L}\p{Nl}\p{No}]+(?:'[\p{L}\p{Nl}\p{No}]+)*|\p{Nd}+(?:[.,]\p{Nd}+)*|[¤?\/,;:!]/gu) || [];
    return tokens.map(token => /^\p{Nd}/u.test(token) ? "#" : token);
  }

  function features(raw, eligible) {
    const words = raw.map(token => token.toLowerCase());
    const seq = ["^", ...words, "$"];
    const shape = ["^"];
    for (const word of words) {
      const tag = common.has(word) || !/^\p{L}/u.test(word) ? word : "*";
      if (tag !== "*" || shape[shape.length - 1] !== "*") shape.push(tag);
    }
    shape.push("$");

    // Repeated features contribute once per input.
    const f = {bias: 1};
    function grams(name, items, weights) {
      weights.forEach((weight, index) => {
        if (!weight) return;
        const n = index + 1;
        for (let i = 0; i + n <= items.length; i++) {
          f[name + n + ":" + items.slice(i, i + n).join(" ")] = weight;
        }
      });
    }
    grams("word", seq, [1, .95, .5]);
    grams("shape", shape, [0, .7, .87, .7, .5]);
    if (shape.length <= 10) f["whole:" + shape.join(" ")] = 1;
    for (let i = 0; i + 2 < seq.length; i++) {
      f["skip:" + seq[i] + " " + seq[i + 2]] = .48;
    }

    const numbers = Math.min(words.filter(word => word === "#").length, 2);
    const slots = Math.min(shape.filter(tag => tag === "*").length, 3);
    f["count:" + numbers + " slots:" + slots] = .65;
    f["count:" + numbers + " size:" + Math.min(words.length, 7)] = .58;
    for (let i = 1; i <= words.length; i++) {
      const word = seq[i];
      const chars = Array.from(word);
      f["n" + numbers + ":" + word] = .48;
      if (i <= 2) f["start" + i + ":" + word] = .58;
      if (i >= words.length - 1) f["end" + (words.length - i) + ":" + word] = .58;
      if (/^\p{Uppercase}/u.test(raw[i - 1]) && chars.length > 1) {
        f["cap-next:" + seq[i + 1]] = .7;
        if (i > 1) f["cap-prev:" + seq[i - 1]] = .6;
      }
      if (word.endsWith("'s")) f["possessive:" + seq[i + 1]] = .76;
      if (chars.length >= 3) f["suffix:" + chars.slice(-3).join("")] = .3;
    }
    if (extraFeatures) extraFeatures(f, words, common, eligible);
    return f;
  }

  return function predict(text, eligible) {
    const logits = Array(model.labels.length + extraWidth).fill(0);
    const f = features(tokenize(text), eligible);
    for (const key of Object.keys(f).sort()) {
      const weights = model.weights[key];
      if (!weights) continue;
      for (let c = 0; c < logits.length; c++) logits[c] += f[key] * weights[c];
    }
    return logits;
  };
}

function softmax(logits) {
  const largest = Math.max(...logits);
  const terms = logits.map(value => Math.exp(value - largest));
  const total = terms.reduce((sum, value) => sum + value, 0);
  return terms.map(value => value / total);
}

function specialistPredictor(model) {
  const logits = specialistLogits(model);
  return text => softmax(logits(text));
}

// The frozen V5 recipe uses log pooling, followed by a one-way specialist check.
// Reuse the unthresholded base scores shown in the other two live cards.
function v5Predictor(recipe, lexical, retrained) {
  const specialist = specialistPredictor(recipe.weights)
  const indices = recipe.weights.labels.map(label => recipe.labels.indexOf(label))
  const logScore = score => Math.log(Math.max(score, 1e-10))
  return function classify(text) {
    const a = lexical(text).scores
    const b = retrained(text).scores
    const logits = a.map((v, i) => (1 - recipe.retrained) * logScore(v) + recipe.retrained * logScore(b[i]))
    const scores = softmax(logits)
    const subset = specialist(text)
    const best = subset.indexOf(Math.max(...subset))
    if (best !== 0) {
      const transfer = recipe.specialist * (1 - subset[0] / subset[best]) * scores[0]
      scores[0] -= transfer
      scores[indices[best]] += transfer
    }
    const winner = scores.indexOf(Math.max(...scores))
    const label = recipe.labels[winner]
    const threshold = winner === 0 ? recipe.cutoff : 0.5
    return {scores, label, decision: scores[winner] >= threshold ? label : 'abstain'}
  }
}
