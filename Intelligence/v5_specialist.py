"""A conditional classifier for the five intents most often confused with each other."""
from collections import Counter
import math
import random
import re
import unicodedata

from dataset import LABELS
from model import probabilities
from v5_data import V5

SPECIALIST = V5 / "specialist.json"
EXPANDED = V5 / "expanded.json"
TARGETS = ("purchase", "clarify", "other_payer", "quote", "other")
INDICES = tuple(LABELS.index(t) for t in TARGETS)
C = range(len(TARGETS))


def tokenize(text):
    text = unicodedata.normalize("NFKC", text).replace("’", "'")
    text = "".join(" ¤ " if unicodedata.category(c) == "Sc" else c for c in text)
    words = re.findall(r"[^\W\d_]+(?:'[^\W\d_]+)*|\d+(?:[.,]\d+)*|[¤?/,;:!]", text)
    return ["#" if t[0].isdecimal() else t for t in words]


def frame(words, common):
    """Back off rare spans to a single slot, keeping word boundaries in the lexical view."""
    shape = ["^"]
    for token in words:
        tag = token if token in common or not token[0].isalpha() else "*"
        if tag != "*" or shape[-1] != "*":
            shape.append(tag)
    return shape + ["$"]


def features(raw, common):
    words = [token.lower() for token in raw]
    seq = ["^", *words, "$"]
    shape = frame(words, common)
    f = {"bias": 1.0}
    for name, items, weights in (("word", seq, (1., .95, .5)), ("shape", shape, (0., .7, .87, .7, .5))):
        for n, weight in enumerate(weights, 1):
            if not weight:
                continue
            for start in range(len(items) - n + 1):
                f[f"{name}{n}:" + " ".join(items[start:start+n])] = weight
    if len(shape) <= 10:
        f["whole:" + " ".join(shape)] = 1.
    for left, right in zip(seq, seq[2:]):
        f[f"skip:{left} {right}"] = .48
    numbers = min(words.count("#"), 2)
    f[f"count:{numbers} slots:{min(shape.count('*'), 3)}"] = .65
    f[f"count:{numbers} size:{min(len(words), 7)}"] = .58
    for i, word in enumerate(words, 1):
        f[f"n{numbers}:{word}"] = .48
        if i <= 2:
            f[f"start{i}:{word}"] = .58
        if i >= len(words)-1:
            f[f"end{len(words)-i}:{word}"] = .58
        if raw[i-1][:1].isupper() and len(word) > 1:
            f["cap-next:" + seq[i+1]] = .70
            if i > 1:
                f["cap-prev:" + seq[i-1]] = .6
        if word.endswith("'s"):
            f["possessive:" + seq[i+1]] = .76
        if len(word) >= 3:
            f["suffix:" + word[-3:]] = .30
    return f


def fit(base, extra, seed=8521):
    # Count support once per base seed family, even when slot values change.
    selected = [r for r in base + extra if r.label in TARGETS]
    data = [tokenize(r.text) for r in selected]
    support = Counter()
    for raw, r in zip(data, selected, strict=True):
        if "-" not in r.id or r.id.endswith("-1"):
            support.update({t.lower() for t in raw})
    common = {k: True for k, n in sorted(support.items()) if n >= 15}
    examples = [features(raw, common) for raw in data]
    counts = Counter(k for x in examples for k in x)
    keys = sorted(k for k, count in counts.items() if count >= 2)
    index = {k: i for i, k in enumerate(keys)}
    encoded = [([(index[k], v) for k, v in sorted(x.items()) if k in index], TARGETS.index(r.label))
               for x, r in zip(examples, selected, strict=True)]
    # No test-derived vocabulary. New contrast pairs count twice and each
    # repeated slot family contributes just two lexical variants per epoch.
    extra_ids = {r.id for r in extra}
    order = [i for i, r in enumerate(selected) if "-" not in r.id]
    order += [i for i, r in enumerate(selected) if r.id in extra_ids]
    families = [i for i, r in enumerate(selected) if "-" in r.id]
    weights = [[0.] * len(C) for _ in keys]
    average = [[0.] * len(C) for _ in keys]
    rng = random.Random(seed)
    for epoch in range(9):
        batch = order + [i for i in families if int(selected[i].id.split("-")[-1]) % 3 == epoch % 3]
        rng.shuffle(batch)
        for i in batch:
            x, label = encoded[i]
            active = [(j, v) for j, v in x if rng.random() >= .17]
            logits = [0.] * len(C)
            for j, value in active:
                w = weights[j]
                for c in C:
                    logits[c] += value * w[c]
            grad = probabilities(logits)
            grad[label] -= 1
            rate = .20 / math.sqrt(1 + epoch) * min(1., 17 / (1 + sum(v*v for _, v in active)))
            for j, value in active:
                w = weights[j]
                for c in C:
                    w[c] -= rate * value * grad[c]
        if epoch >= 5:
            for avg, w in zip(average, weights, strict=True):
                for c in C:
                    avg[c] += .25 * w[c]
    return dict(labels=TARGETS, common=common,
                weights={k: [round(v*.83, 7) for v in w] for k, w in zip(keys, average, strict=True)})


def predict(model, text):
    logits = [0.] * len(C)
    for k, x in sorted(features(tokenize(text), model["common"]).items()):
        weights = model["weights"].get(k)
        if weights:
            for c in C:
                logits[c] += x * weights[c]
    return probabilities(logits)


if __name__ == "__main__":
    import argparse
    from train import packed, publish
    from v5_data import specialist_pairs
    from v5_folds import training_rows

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--expanded", action="store_true")
    args = parser.parse_args()
    model = fit(training_rows(), specialist_pairs(args.expanded))
    print(len(model["weights"]), "specialist features")
    publish(EXPANDED if args.expanded else SPECIALIST, packed(model) + "\n", args.check)
