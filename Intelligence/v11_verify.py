"""Independent text-to-proposal checker. No extractor scores or inferred training labels."""
import argparse
from collections import Counter
from math import sqrt
from random import Random

from train import packed, publish
from v6_model import sigmoid
from v7_data import Example
from v7_spans import tokenize
from v9_guard import safe_amount
from v10_data import annotations
from v10_network import MAX_ITEM, kind
from v11_data import training, V11

CHECK = V11 / "verifier.json"


def intervals(tokens):
    """Candidate item intervals in a message with one payment token."""
    for i, (w, _, _) in enumerate(tokens):
        if kind(w) != 1:
            continue
        for j in range(i, min(len(tokens), i+MAX_ITEM)):
            category = kind(tokens[j][0])
            if category >= 2:
                break
            if category == 1:
                yield i, j


def features(words, i, j):
    """Inspect item boundaries and the sentence with and without the proposed item."""
    before, item, after = words[:i], words[i:j+1], words[j+1:]
    masked = ["^", *before, "<item>", *after, "$"]
    p = masked.index("#num")
    at = i+1
    f = {"bias": 1., "length:"+str(min(5, len(item))): .55,
         "gap:"+str(max(-5, min(5, at-p))): .65,
         "around:"+masked[at-1]+" "+masked[at+1]: .85,
         "start:"+item[0]: .65, "end:"+item[-1]: .65}
    for seq, name, weight in ((masked, "m", .87), (words, "w", .57)):
        for n in (1, 2, 3):
            for k in range(len(seq)-n+1):
                f[name+str(n)+":"+" ".join(seq[k:k+n])] = weight / sqrt(n)
    for token in item:
        f["item:"+token] = .73
        f["suffix:"+token[-3:]] = .38
    for k, token in enumerate(masked):
        if k == at:
            continue
        side = ("l" if k < at else "r")+("l" if k < p else "r")
        f[side+":"+token] = .58
        if abs(k-p) <= 3:
            f["price"+str(k-p)+":"+token] = .55
        if abs(k-at) <= 3:
            f["edge"+str(k-at)+":"+token] = .7
        for q in range(len(token)-2):
            f["tri:"+token[q:q+3]] = .25
    return f


def examples(rows):
    rng = Random(1109)
    annotations_by_id = annotations()
    for r in rows:
        if r.ready is None or not safe_amount(r.text):
            continue
        tokens = tokenize(r.text)
        words = [t[0] for t in tokens]
        choices = list(intervals(tokens))
        if not choices:
            continue
        gold = r if isinstance(r, Example) else annotations_by_id.get(r.id)
        # Oversampled templates contribute less weight per individual variant.
        w = .35 if "-" in r.id else 1.
        if r.ready:
            if not gold or not gold.paid or gold.bill or gold.paid != next(
                    r.text[a:b] for word, a, b in tokens if word == "#num"):
                continue
            yes = [(i, j) for i, j in choices if r.text[tokens[i][1]:tokens[j][2]] == gold.item]
            if not yes:
                continue
            for i, j in yes:
                yield features(words, i, j), "correct", 2*w/len(yes)
            wrong = [pair for pair in choices if pair not in yes]
            rng.shuffle(wrong)
            # Prefer plausible off-by-one boundaries to obviously long spans.
            a, b = yes[0]
            wrong.sort(key=lambda pair: abs(pair[0]-a)+abs(pair[1]-b))
            negatives, label = wrong[:3], "wrongItem"
        else:
            rng.shuffle(choices)
            negatives, label = [c for c in choices if c[1]-c[0] <= 2][:4], "ineligible"
        for i, j in negatives:
            yield features(words, i, j), label, w/len(negatives)


def fit(rows):
    samples = list(examples(rows))
    counts = Counter(k for f, _, _ in samples for k in f)
    keys = sorted(k for k, n in counts.items() if n >= 3)
    index = {k: i for i, k in enumerate(keys)}
    xs = [([(index[k], v) for k, v in sorted(f.items()) if k in index], int(label == "correct"), w)
          for f, label, w in samples]
    stats = Counter(label for _, label, _ in samples)
    del samples
    rng = Random(1151)
    weights, average = [0.]*len(keys), [0.]*len(keys)
    for epoch in range(12):
        rng.shuffle(xs)
        for x, y, weight in xs:
            active = [(k, v) for k, v in x if rng.random() >= .18]
            p = sigmoid(sum(weights[k]*v for k, v in active))
            step = .125 * (y-p) * weight / sqrt(1+epoch)
            for k, v in active:
                weights[k] += step*v
        if epoch >= 7:
            for k, w in enumerate(weights):
                average[k] += w/5
    print(stats, len(keys), "features")
    return dict(samples=stats, weights={k: round(w, 8) for k, w in zip(keys, average, strict=True)})


def score(model, words, i, j):
    w = model["weights"]
    return sigmoid(sum(w.get(k, 0.)*v for k, v in sorted(features(words, i, j).items())))


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--check", action="store_true")
    args = p.parse_args()
    publish(CHECK, packed(fit(training()))+"\n", args.check)
