"""Fit V13 without giving the base model access to the message it is scoring."""
import argparse
from collections import Counter
from dataclasses import dataclass
from math import sqrt
from pathlib import Path
from random import Random

from train import packed, publish, results
from v7_data import Example, load
from v10_data import annotations
import v11_data
import v11_network
import v12_candidates as proposals
import v12_data
import v12_oof
from v13_joint import V13, CONTROL, FULL, distribution, features


@dataclass
class Sample:
    target: int
    weight: float
    gate: dict
    spans: list


def examples(predictions, labels, counts):
    for r, z in predictions:
        counts["seen"] += 1
        if r.ready is None:
            counts["unlabeled"] += 1
            continue
        s = proposals.make(r.text, z)
        if not s:
            counts["noCandidates"] += 1
            continue
        y = 0
        if r.ready:
            gold = r if isinstance(r, Example) else labels.get(r.id)
            targets = [i+1 for i, c in enumerate(s.alternatives)
                       if gold and not gold.bill and gold.item == r.text[slice(*c.item)]
                       and gold.paid == r.text[slice(*c.paid)]]
            if len(targets) != 1:
                counts["unresolvedPositive"] += 1
                continue
            y, = targets
        # Discount generated families. Never pass a source identifier to the scorer.
        weight = .35 if "-" in r.id else 1.
        if r.id.startswith(("V12", "V13")):
            weight *= 2.
        counts["purchase" if y else "hold"] += 1
        counts["alternatives"] += len(s.alternatives)
        yield Sample(y, weight, *features(s, z))


def encode(data):
    def index(vectors):
        counts = Counter()
        for x in vectors:
            counts.update(set(x))
        return {k: i for i, k in enumerate(sorted(k for k, v in counts.items() if v >= 3))}

    def sparse(x, ids):
        return [(ids[k], v) for k, v in sorted(x.items()) if k in ids]

    gate = index(r.gate for r in data)
    # Repeated variants from one message count only once for vocabulary selection.
    spans = index({k for f in r.spans for k in f} for r in data)
    encoded = [(r.target, r.weight, sparse(r.gate, gate), [sparse(f, spans) for f in r.spans]) for r in data]
    return gate, spans, encoded


def residuals(p, y):
    # Each non-hold score contains the same gate term. Its derivative is
    # the sum over all pair errors, including the chosen pair if present.
    return float(y == 0) - p[0], [v - (y == i) for i, v in enumerate(p[1:], 1)]


def fit(data):
    gate, spans, encoded = encode(data)
    a, b = [0.]*len(gate), [0.]*len(spans)
    totals = [[0.]*len(a), [0.]*len(b)]
    rng = Random(1319)
    for epoch in range(16):
        rng.shuffle(encoded)
        for target, weight, x, ys in encoded:
            base = sum(a[k]*v for k, v in x)
            pred = distribution(base, [sum(b[k]*v for k, v in y) for y in ys])
            dg, ds = residuals(pred, target)
            step = weight*.055/sqrt(epoch+1)
            for k, v in x:
                a[k] -= step*dg*v
            for error, y in zip(ds, ys, strict=True):
                factor = step*error
                for k, v in y:
                    b[k] -= factor*v
        if epoch >= 10:
            for summed, weights in zip(totals, (a, b), strict=True):
                for k, value in enumerate(weights):
                    summed[k] += value/6
    return {name: {k: round(weights[i], 9) for k, i in mapping.items()}
            for name, weights, mapping in zip(("gate", "span"), totals, (gate, spans), strict=True)}


def run(directory, control, check):
    stats = {"folds": Counter()}
    labels = annotations()
    pairs = v12_oof.load(directory, v11_data.training())
    data = list(examples(pairs, labels, stats["folds"]))
    # Both sets postdate the frozen neural weights. V12 was used only by
    # the old verifier, which is excluded from all learned V13 features.
    sources = {"v12": v12_data.load("train")}
    if not control:
        sources["v13"] = load("train", V13)
    for key, rows in sources.items():
        stats[key] = Counter()
        raw = v11_network.predict(directory.resolve()/"net", rows)
        data.extend(examples(((r, raw[r.id]) for r in rows), labels, stats[key]))
    print(stats, flush=True)
    model = fit(data)
    stats["features"] = {k: len(v) for k, v in model.items()}
    publish(CONTROL if control else FULL, packed(model)+"\n", check)
    publish(V13/("control_counts.json" if control else "training.json"), results(stats), check)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--control", action="store_true")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    run(args.directory, args.control, args.check)
