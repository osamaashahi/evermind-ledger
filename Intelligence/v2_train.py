"""Choose V2 using development only. Inference reuses the frozen Swift feature format."""
import argparse
from collections import Counter
import json
import math
import random

from dataset import LABELS
from model import CLASSES, features, fit, probabilities, scores
from train import ASSETS, MODEL, RESULTS, classification, packed, publish, results, routing
from v2_data import fit_data

WEIGHTS = ASSETS / "IntentV2.json"
GRID = [x / 100 for x in range(35, 100, 5)] + [0.98, 0.99, 0.999]


def robust_fit(old, new, *, dropout, repeats, common=None, seed=2319, ranking=None):
    # Each of the 810 synthetic seed families already contributes six rows.
    # Blend new independent wording more heavily than an individual slot fill.
    rows = old + new
    source = [features(r.text, "mixed", common) for r in rows]
    counts = Counter(key for x in source for key in x)
    names = sorted(k for k in counts if counts[k] >= 2)
    index = {k: i for i, k in enumerate(names)}
    examples = [([(index[k], v) for k, v in sorted(x.items()) if k in index], LABELS.index(r.label))
                for x, r in zip(source, rows, strict=True)]
    order = list(range(len(old))) + list(range(len(old), len(rows))) * repeats
    # An optional V4 training objective adds pairwise ranking updates.
    # Earlier experiments have no extra positions or changes to their RNG.
    if ranking:
        pairs = ranking(rows, examples)
        order += list(range(len(rows), len(rows) + len(pairs))) * repeats
    weights = [[0.0] * len(LABELS) for _ in names]
    bias = [0.0] * len(LABELS)
    avg = [[0.0] * len(LABELS) for _ in names]
    offset = [0.0] * len(LABELS)
    rng = random.Random(seed)
    for epoch in range(8):
        rng.shuffle(order)
        for pos in order:
            if pos >= len(rows):
                pairs[pos - len(rows)](weights, rng, dropout, epoch)
                continue
            active, target = examples[pos]
            if dropout:
                active = [(i, x) for i, x in active if rng.random() >= dropout]
            logits = bias.copy()
            for i, x in active:
                w = weights[i]
                for c in CLASSES:
                    logits[c] += x * w[c]
            error = probabilities(logits)
            error[target] -= 1
            # Bound the contribution of verbose examples. Feature dropout and
            # epoch averaging regularize the sparse linear classifier.
            rate = (0.24 / math.sqrt(epoch + 1)) * min(1, 24 / (1 + sum(x*x for _, x in active)))
            for c in CLASSES:
                bias[c] -= rate * error[c]
            for i, x in active:
                w = weights[i]
                step = rate * x
                for c in CLASSES:
                    w[c] -= step * error[c]
        if epoch >= 4:
            for base, snapshot in zip([offset] + avg, [bias] + weights, strict=True):
                for c in CLASSES:
                    base[c] += snapshot[c] * 0.25

    def scale(row):
        return [round(x * (1 - dropout), 7) for x in row]

    return dict(version=2 if common else 1, design="subword", features="mixed", labels=list(LABELS),
                **({"common": common} if common else {}),
                bias=[round(b, 7) for b in offset],
                weights={key: scale(w) for key, w in zip(names, avg, strict=True)})


def candidates(old, new):
    yield "moreData", fit(old + new, "subword")
    yield "weighted", robust_fit(old, new, dropout=0, repeats=3)
    yield "dropout", robust_fit(old, new, dropout=0.25, repeats=3)


def measure(model, development):
    vectors = [scores(model, r.text) for r in development]
    info = classification(development, vectors)
    cutoff = routing(development, vectors, model.get("cutoff", 0.55))
    return vectors, info, cutoff


def choose(rows, vectors):
    options = [routing(rows, vectors, t) for t in GRID]
    # Require observed precision >= 95% and a nonempty set of referrals.
    ok = [r for r in options if r["captured"] > 0 and r["captured"] >= 19 * r["false"]]
    return max(ok, key=lambda r: (r["captured"], -r["false"], -r["cutoff"]), default=None)


def train():
    old, new, development = fit_data()
    baseline = json.loads(MODEL.read_text(encoding="utf-8"))
    _, v1, prior = measure(baseline, development)
    trials = {"v1": {"top": v1, "route": prior}}
    rank, best, selected = None, None, None
    for name, candidate in candidates(old, new):
        vectors, info, base = measure(candidate, development)
        operating = choose(development, vectors)
        trials[name] = {"top": info, "atOriginalCutoff": base, "route": operating}
        if not operating:
            continue
        candidate["cutoff"] = operating["cutoff"]
        accuracy = info["correct"] / info["total"]
        recall = operating["captured"] / (operating["captured"] + operating["missed"])
        score = (accuracy + recall, info["macroF1"], -operating["false"])
        if rank is None or score > rank:
            rank, best, selected = score, candidate, name
    if best is None:
        raise ValueError("No candidate met the development precision constraint")
    return best, dict(training=len(old) + len(new), added=len(new), development=len(development),
                      candidates=trials, selected=selected, features=len(best["weights"]))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    model, summary = train()
    for name, row in summary["candidates"].items():
        print(name, row["top"]["correct"], "/", row["top"]["total"], row["route"])
    print("Selected", summary["selected"], summary["features"], "features")
    publish(WEIGHTS, packed(model) + "\n", args.check)
    publish(RESULTS / "v2_validation.json", results(summary), args.check)


if __name__ == "__main__":
    main()
