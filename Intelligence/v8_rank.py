"""Joint log-linear choice of a product, a personal payment and a distinct group total."""
import argparse
from collections import Counter
from itertools import product
import json
from math import log, sqrt
from pathlib import Path
from random import Random

from model import probabilities
from train import packed, publish
import v7_data
import v7_spans as generator
from v8_data import FOLDS, V8, fold, fresh

MODEL = V8 / "ranker.json"
SPANS = V8 / "candidates.json"
LIMITS = (6, 2, 2)


def vocabulary(rows):
    """Learn a smooth measure of word association with item names."""
    inside, all_words = Counter(), Counter()
    for row in rows:
        inside.update(t for t, _, _ in generator.tokenize(row.item))
        all_words.update(t for t, _, _ in generator.tokenize(row.text))
    return {w: round(log((inside[w]+1)/(n-inside[w]+2)), 6) for w, n in sorted(all_words.items())
            if n >= 2 and w[:1].isalpha()}


def shortlist(spans, text):
    ctx = generator.context(text, spans["common"])
    tokens, words, _, _ = ctx
    start = {t[1]: i for i, t in enumerate(tokens)}
    end = {t[2]: i for i, t in enumerate(tokens)}
    lists = []
    for k, limit in zip(v7_data.FIELDS, LIMITS, strict=True):
        weights = spans[k]["weights"]
        candidates = []
        for (a, b), f in generator.candidates(ctx, k == "item"):
            value = sum(weights.get(key, 0.)*x for key, x in sorted(f.items()))
            candidates.append((start[a], end[b], value))
        candidates.sort(key=lambda c: -c[2])
        lists.append([(-1, -1, 0.)] + candidates[:limit])
    return tokens, words, lists


def evidence(words, vocab, options):
    item, paid, bill = options
    i, j = item[:2]
    p, b = paid[0], bill[0]
    size = len(words)
    f = {}
    role = str(int(p >= 0)) + str(int(b >= 0))
    f["role:"+role] = 1.
    f["form:"+str(int(i >= 0))+role] = .65
    for field, (_, _, score) in zip(v7_data.FIELDS, options, strict=True):
        f["s:"+field] = min(12., max(-12., score))*.24

    def at(pos):
        return "^" if pos < 0 else "$" if pos >= size else words[pos]

    if i >= 0:
        f["len:"+str(j-i)] = .6
        left, right = at(i-1), at(j+1)
        f["left:"+left] = .76
        f["right:"+right] = .76
        f["outer:"+left+" "+right] = .5
        f["start:"+at(i)] = .52
        f["end:"+at(j)] = .52
        f["before:"+at(i-2)+" "+left] = .43
        f["after:"+right+" "+at(j+2)] = .43
        f["place:"+str(min(4, i))+" "+str(min(4, size-j-1))] = .42
        strength = [vocab.get(t, 0.) for t in words[i:j+1]]
        for name, x in (("first", strength[0]), ("last", strength[-1]), ("min", min(strength)),
                        ("mean", sum(strength)/len(strength)), ("prev", vocab.get(left, 0.)),
                        ("next", vocab.get(right, 0.))):
            f["mass:"+name] = x*.4
        for h in range(i, j+1):
            w = words[h]
            f["inside:"+w] = .53
            f["endings:"+w[-3:]] = .34
            if not w[:1].isalpha():
                f["punct"] = 1.
        # Allow a cue outside the proposed noun phrase to compete with nearer evidence.
        for h, t in enumerate(words):
            if h < i or h > j:
                side = "past:" if h < i else "future:"
                f[side+t] = .36

    for token, a, other in (("p", p, b), ("b", b, p)):
        if a < 0:
            continue
        f[token+"L:"+at(a-1)] = .68
        f[token+"R:"+at(a+1)] = .68
        f[token+"order:"+str(int(other >= 0))+" "+str(a < other)] = .65
        for h, w in enumerate(words):
            if h == a:
                continue
            f[token+("pre:" if h < a else "post:")+w] = .46
            if abs(h-a) <= 3:
                f[token+"near:"+w] = .41
        if i < 0:
            continue
        left, right = (a, i) if a < i else (j, a)
        mid = words[left+1:right]
        prefix = token + ("+" if i < a else "-")
        f[prefix+"gap:"+str(min(6, len(mid)))] = .67
        f[prefix+"link:"+" ".join(mid)] = .72
        for w in mid:
            f[prefix+"between:"+w] = .52
        f[prefix+"inner:"+at(left+1)+" "+at(right-1)] = .4
    return f


def choices(spans, vocab, text):
    tokens, words, lists = shortlist(spans, text)
    for triple in product(*lists):
        if triple[1][0] >= 0 and triple[1][0] == triple[2][0]:
            continue
        offsets = tuple((tokens[a][1], tokens[b][2]) if a >= 0 else None for a, b, _ in triple)
        yield offsets, evidence(words, vocab, triple), sum(x[-1] for x in triple)


def train_data(directory):
    base = [r for r in v7_data.training() if r.event]
    for j in range(FOLDS+1):
        if j < FOLDS:
            source = directory / f"fold{j}.json"
            rows = [r for r in base if fold(r) == j]
            vocab = vocabulary([r for r in base if fold(r) != j])
        else:
            # V7 never saw any of the new training examples.
            source = generator.SPANS
            rows = [r for r in fresh() if r.event]
            vocab = vocabulary(base)
        spans = json.loads(source.read_bytes())
        for r in rows:
            gold = (r.item, r.paid, r.bill)
            group, matches = [], []
            for pos, (offsets, f, _) in enumerate(choices(spans, vocab, r.text)):
                guess = tuple(r.text[s[0]:s[1]] if s else "" for s in offsets)
                if guess == gold:
                    matches.append(pos)
                group.append(f)
            yield group, matches


def fit(directory):
    examples = []
    support = Counter()
    skipped = 0
    for group, matches in train_data(directory):
        if len(matches) != 1 or len(group) < 2:
            skipped += 1
            continue
        support.update({k for f in group for k in f})
        examples.append((group, matches[0]))
    keys = sorted(k for k, n in support.items() if n >= 3)
    ids = {k: i for i, k in enumerate(keys)}
    for i, (group, target) in enumerate(examples):
        examples[i] = ([[(ids[k], x) for k, x in sorted(f.items()) if k in ids] for f in group], target)
    weights, avg = [0.]*len(keys), [0.]*len(keys)
    order = list(range(len(examples)))
    rng = Random(801)
    for epoch in range(10):
        rng.shuffle(order)
        for index in order:
            group, target = examples[index]
            delta = probabilities([sum(weights[k]*x for k, x in f) for f in group])
            delta[target] -= 1
            for error, f in zip(delta, group, strict=True):
                if abs(error) < 1e-6:
                    continue
                step = .085 * error / sqrt(1+epoch)
                for k, x in f:
                    weights[k] -= step*x
        if epoch >= 5:
            for i, w in enumerate(weights):
                avg[i] += .2*w
    rows = [r for r in v7_data.training() + fresh() if r.event]
    return dict(rows=len(examples), skipped=skipped, vocab=vocabulary(rows),
                weights={k: round(v, 7) for k, v in zip(keys, avg, strict=True)})


def scores(model, spans, text):
    w = model["weights"]
    return [(offsets, initial, sum(w.get(k, 0.)*v for k, v in sorted(f.items())))
            for offsets, f, initial in choices(spans, model["vocab"], text)]


def decode(table, weight):
    # Complete records compete. Confidence is the marginal mass on each selected span.
    logits = [(1-weight)*a + weight*b for _, a, b in table]
    ps = probabilities(logits)
    selected = table[logits.index(max(logits))][0]
    fields = {}
    for i, key in enumerate(v7_data.FIELDS):
        s = selected[i]
        if s:
            mass = sum(p for (options, _, _), p in zip(table, ps, strict=True) if options[i] == s)
            fields[key] = dict(start=s[0], end=s[1], score=mass)
        else:
            fields[key] = None
    return fields


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("part", choices=("spans", "ranker"))
    parser.add_argument("--folds", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.part == "spans":
        model = generator.fit(v7_data.training() + fresh())
        print({k: model[k]["examples"] for k in v7_data.FIELDS})
        publish(SPANS, packed(model) + "\n", args.check)
    else:
        if args.folds is None:
            parser.error("Rebuild training-only generators with v8_folds.py and supply --folds")
        model = fit(args.folds)
        print("Ranker", model["rows"], "skipped", model["skipped"])
        publish(MODEL, packed(model) + "\n", args.check)
