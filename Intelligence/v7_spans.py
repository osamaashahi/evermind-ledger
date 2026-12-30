"""A conditional log-linear span model. Every answer is a slice of the current message."""
from collections import Counter
from math import sqrt
from random import Random
import unicodedata

from model import probabilities
from v7_data import FIELDS, TOK, V7

SPANS = V7 / "spans.json"
MAX_WORDS = 8


def tokenize(text):
    tokens = []
    for m in TOK.finditer(text):
        word = unicodedata.normalize("NFKC", m[0]).lower().replace("’", "'")
        if m[0][0].isdecimal():
            word = "#num"
        elif unicodedata.category(m[0][0]) == "Sc":
            word = "#cur"
        tokens.append((word, m.start(), m.end()))
    return tokens


def context(text, common):
    tokens = tokenize(text)
    words = [t[0] for t in tokens]
    shapes = [w if w in common or not w[:1].isalpha() else "*" for w in words]
    nums = [i for i, w in enumerate(words) if w == "#num"]
    return tokens, words, shapes, nums


def candidates(ctx, item):
    tokens, words, shapes, nums = ctx
    size = len(words)
    count = str(min(3, len(nums)))
    spans = []
    for i, w in enumerate(words):
        if item:
            if not w[:1].isalpha():
                continue
            for j in range(i, min(size, i+MAX_WORDS)):
                if words[j] in ("#num", "#cur"):
                    break
                if words[j][:1].isalpha():
                    spans.append((i, j))
        elif w == "#num":
            spans.append((i, i))

    def at(seq, pos):
        return "^" if pos < 0 else "$" if pos >= size else seq[pos]

    for i, j in spans:
        w = words[i]
        f = {"bias": 1., "numbers:"+count: .7}
        left, right = at(words, i-1), at(words, j+1)
        f["around:"+left+" "+right] = .9
        f["first:"+str(min(i, 4))] = .5
        f["last:"+str(min(size-1-j, 4))] = .5
        for sign, start, side in ((-1, i, "l"), (1, j, "r")):
            for d, weight in enumerate((1., .68, .43, .28), 1):
                f[side+str(d)+":"+at(words, start+sign*d)] = weight
            f[side+"2:"+" ".join(at(words, start+sign*d) for d in (1, 2))] = .86
            for n in (1, 2, 3, 4):
                f[side+"s"+str(n)+":"+" ".join(at(shapes, start+sign*d) for d in range(1, n+1))] = .72
        if item:
            f["len:"+str(j-i)] = 1.
            f["in:"+ " ".join(shapes[i:j+1])] = .85
            f["open:"+w] = .85
            f["close:"+words[j]] = .85
            f["openPair:"+left+" "+w] = .72
            f["closePair:"+words[j]+" "+right] = .72
            f["edge:"+at(shapes,i-1)+" "+shapes[i]+" "+shapes[j]+" "+at(shapes,j+1)] = .66
            for p in range(i, j+1):
                t = words[p]
                f["contains:"+t] = .85
                if i < p < j:
                    f["middle:"+t] = .58
                if len(t) >= 3:
                    f["suffix:"+t[-3:]] = .28
            for n in nums:
                f["gap:"+str(max(-5, min(5, n - (i if n < i else j))))] = .7
        else:
            k = nums.index(i)
            f["order:"+count+" "+str(k)] = 1.
            f["pre:"+count+" "+left] = .72
            f["post:"+count+" "+right] = .72
            for p, t in enumerate(words):
                if p == i:
                    continue
                side = "before:" if p < i else "after:"
                f[side+t] = .55
                if len(nums) > 1:
                    f["slot"+str(k)+":"+t] = .44
                if abs(i-p) < 4:
                    f["near:"+t] = .56
        yield (tokens[i][1], tokens[j][2]), f


def encode(data, field, common):
    examples, counts = [], Counter()
    for r, ctx in data:
        choices = list(candidates(ctx, field == "item"))
        if not choices:
            continue
        gold = getattr(r, field)
        indices = [n for n, ((a, b), _) in enumerate(choices, 1) if r.text[a:b] == gold]
        if gold and len(indices) != 1:
            continue
        counts.update({k for _, features in choices for k in features})
        examples.append((indices[0] if gold else 0, [f for _, f in choices]))
    keys = sorted(k for k, n in counts.items() if n >= 2)
    mapping = {k: i for i, k in enumerate(keys)}
    inputs = [(target, [[(mapping[k], v) for k, v in sorted(f.items()) if k in mapping]
                        for f in group]) for target, group in examples]
    return keys, inputs


def fit_field(data, field, common):
    # Marginal log likelihood over all candidate spans and one null answer.
    keys, inputs = encode(data, field, common)
    weights = [0.]*len(keys)
    average = weights.copy()
    random = Random(713)
    order = list(range(len(inputs)))
    for epoch in range(14):
        random.shuffle(order)
        for index in order:
            target, group = inputs[index]
            scores = [0.] + [sum(weights[k]*v for k, v in x) for x in group]
            error = probabilities(scores)
            error[target] -= 1.
            step = .21 / sqrt(1 + epoch)
            for e, x in zip(error[1:], group, strict=True):
                if abs(e) < 1e-7:
                    continue
                delta = e*step
                for k, v in x:
                    weights[k] -= delta * v
        if epoch >= 8:
            for i, w in enumerate(weights):
                average[i] += w / 6
    return dict(examples=len(inputs), weights={k: round(v, 7) for k, v in zip(keys, average, strict=True)})


def fit(rows):
    data = [r for r in rows if r.event]
    counts = Counter()
    for r in data:
        if "-" not in r.id or r.id.endswith("-1"):
            counts.update({w for w, _, _ in tokenize(r.text)})
    common = {w: True for w, n in sorted(counts.items()) if n >= 9}
    examples = [(r, context(r.text, common)) for r in data]
    return dict(common=common, **{k: fit_field(examples, k, common) for k in FIELDS})


def predict(model, text):
    ctx = context(text, model["common"])
    out = {}
    for item, fields in ((True, ("item",)), (False, ("paid", "bill"))):
        choices = [(span, sorted(f.items())) for span, f in candidates(ctx, item)]
        for field in fields:
            weights = model[field]["weights"]
            logits = [0.] + [sum(weights.get(k, 0.)*v for k, v in f) for _, f in choices]
            p = probabilities(logits)
            best = max(range(1, len(p)), key=p.__getitem__, default=0)
            if best:
                start, end = choices[best-1][0]
                # Margin against the null class permits abstention without changing span order.
                out[field] = dict(start=start, end=end, score=p[best], null=p[0])
            else:
                out[field] = None
    return out
