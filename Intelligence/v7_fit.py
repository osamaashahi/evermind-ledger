"""Fit transaction intent, evidence, clarification and source spans without reading evaluation labels."""
import argparse
from collections import Counter
from math import sqrt
import random

from model import probabilities
from train import packed, publish
import v6_data
import v6_model
from v7_data import V7, TRAIN, REASONS, load, training
import v7_spans

HEADS = V7 / "heads.json"
WHY = V7 / "reasons.json"
RECIPE = V7 / "recipe.json"
CLASSES = REASONS[1:]


def fit_reasons(rows):
    # Condition on a personal expense. Only explicitly labeled reasons are used.
    rows = [r for r in rows if r.event]
    common, keys, features = v6_model.encode(rows)
    targets = [CLASSES.index(r.reason) for r in rows]
    dims = range(len(CLASSES))
    weights = [[0.] * len(dims) for _ in keys]
    average = [[0.] * len(dims) for _ in keys]
    rng = random.Random(704)
    order = list(range(len(rows)))
    for epoch in range(16):
        rng.shuffle(order)
        for i in order:
            x = [(k, value) for k, value in features[i] if rng.random() > .16]
            error = probabilities([sum(weights[k][c]*v for k, v in x) for c in dims])
            error[targets[i]] -= 1
            rate = .26 / sqrt(1+epoch) * min(1., 30 / (1+sum(v*v for k, v in x)))
            for k, value in x:
                w = weights[k]
                for c in dims:
                    w[c] -= value*rate*error[c]
        if epoch >= 8:
            for a, w in zip(average, weights, strict=True):
                for c in dims:
                    a[c] += w[c]/8
    return dict(labels=CLASSES, examples=len(rows), common=common, weights={
        k: [round(v, 7) for v in w] for k, w in zip(keys, average, strict=True)})


def reasons(model, text):
    x = sorted(v6_model.features(text, model["common"]).items())
    active = [(model["weights"][k], v) for k, v in x if k in model["weights"]]
    scores = probabilities([sum(w[c]*v for w, v in active) for c in range(len(CLASSES))])
    return dict(zip(CLASSES, scores, strict=True))


def fit(part, check):
    if part in ("all", "reasons"):
        fresh = [r for name in TRAIN for r in load(name)]
        print("New labels", Counter(r.reason for r in fresh), flush=True)
        publish(WHY, packed(fit_reasons(fresh)) + "\n", check)
    if part in ("all", "context"):
        # Role expansion changes source extraction and reasons only.
        rows = v6_data.training() + [r for name in TRAIN if name != "roles" for r in load(name)]
        print("Joint classification", len(rows), flush=True)
        publish(HEADS, packed(v6_model.fit(rows, seed=741)) + "\n", check)
    if part in ("all", "spans"):
        rows = training()
        if len({r.id for r in rows}) != len(rows):
            raise ValueError("Duplicate span training row")
        print("Span supervision", len(rows), flush=True)
        model = v7_spans.fit(rows)
        print("Fitted", {k: model[k]["examples"] for k in v7_spans.FIELDS})
        publish(v7_spans.SPANS, packed(model) + "\n", check)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--part", choices=("all", "context", "spans", "reasons"), default="all")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    fit(args.part, args.check)
