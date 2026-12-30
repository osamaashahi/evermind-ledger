"""One follow-up restricted to the decision to propose a payment for verification."""
import argparse
import csv
import json
from math import sqrt
from pathlib import Path
import random

from model import scores
from train import RESULTS, packed, publish, results
from v5_base import predict as multiview
from v5_data import signatures
from v6_data import V6, Example, earlier, read, training
from v6_fit import LEXICAL
from v6_model import MODEL, NB, RECIPE, encode, features, predict, sigmoid, single_number
from v6_train import CUTOFFS, Output, classify, metrics

WEIGHTS = V6 / "evidence.json"
SELECTION = RESULTS / "v6b_validation.json"
PAIRS = ("exact", "role")


def pairs():
    out = []
    for name in PAIRS:
        with (V6 / (name + ".csv")).open(encoding="utf-8", newline="") as f:
            for r in csv.DictReader(f):
                for k in ("complete", "incomplete"):
                    out.append(Example(r["id"] + k[0], "purchase", r[k], 1, int(k == "complete")))
    return out


def audit():
    previous = earlier() + training() + read("blind") + read("dev")
    seen = [set(v) for v in zip(*(signatures(r.text) for r in previous))]
    ids = {r.id for r in previous}
    for row in read("followup") + pairs():
        if row.id in ids:
            raise ValueError(f"Repeated id {row.id}")
        ids.add(row.id)
        for k, used in zip(signatures(row.text), seen, strict=True):
            if k in used:
                raise ValueError(f"Overlap at {row.id}")
            used.add(k)


def fit():
    base = [r for r in training() if r.ready is not None and single_number(r.text)]
    rows = base + pairs()
    common, keys, inputs = encode(rows)
    weights = [0.]*len(keys)
    avg = [0.]*len(keys)
    order = list(range(len(rows))) + list(range(len(base), len(rows)))
    rng = random.Random(6215)
    for epoch in range(12):
        rng.shuffle(order)
        for i in order:
            active = [(j, x) for j, x in inputs[i] if rng.random() >= .2]
            grad = sigmoid(sum(x*weights[j] for j, x in active)) - rows[i].ready
            rate = .28 / sqrt(1 + epoch) * min(1., 26/(1+sum(x*x for _, x in active)))
            for j, x in active:
                weights[j] -= rate * x * grad
        if epoch >= 6:
            for i, w in enumerate(weights):
                avg[i] += w / 6
    return dict(labels=["ready"], rows=len(rows), common=common,
                weights={k: [round(v, 7)] for k, v in zip(keys, avg, strict=True)})


def evidence(model, text):
    f = features(text, model["common"])
    return sigmoid(sum(model["weights"].get(k, [0])[0] * x for k, x in sorted(f.items())))


def refine(previous, score, config):
    weight = config["weight"]
    value = ((1-weight)*previous["readyScore"] + weight*score) if previous["readyScore"] else 0.
    return dict(previous, readyScore=value, ready=value >= config["cutoff"])


def choose(rows, base, scores_by_id):
    positives = sum(r.ready for r in rows)
    floor = sum(r.ready and base[r.id]["ready"] for r in rows)
    trials = []
    for w in (0., .25, .5, .75, 1.):
        values = [(r.ready, refine(base[r.id], scores_by_id[r.id], dict(weight=w, cutoff=1))["readyScore"])
                  for r in rows]
        candidates = []
        for cutoff in CUTOFFS:
            tp = sum(y and prob >= cutoff for y, prob in values)
            fp = sum(not y and prob >= cutoff for y, prob in values)
            key = (max(0, floor - tp), fp, -tp)
            candidates.append(dict(rank=key, config=dict(weight=w, cutoff=cutoff),
                                   stats=metrics(tp, fp, positives, len(rows))))
        trials.append(min(candidates, key=lambda t: t["rank"]))
    trials.sort(key=lambda t: t["rank"])
    # Preserve the winning configuration even if the new feature loses.
    # Evaluate the best nonzero challenger separately to measure the tradeoff.
    challenger = next(t["config"] for t in trials if t["config"]["weight"] > 0)
    return dict(floor=floor, trials=trials, selected=trials[0]["config"], challenger=challenger)


def development(source, rows):
    # The frozen V6 recipe assigns zero to both pre-V6 components.
    recipe = json.loads(RECIPE.read_bytes())
    if recipe["intent"]["weights"][:2] != [0., 0.]:
        raise ValueError("Expected the V6-only blend")
    heads = json.loads(MODEL.read_bytes())
    lexical = json.loads(LEXICAL.read_bytes())
    base = {}
    for r, nb in zip(rows, multiview(source, NB, rows), strict=True):
        v, event, ready = predict(heads, r.text)
        out = Output([None, None, scores(lexical, r.text), nb, v], event, ready, single_number(r.text))
        base[r.id] = classify(out, recipe)[1]
    return base


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    model = fit()
    rows = read("dev")
    report = choose(rows, development(args.source, rows), {r.id: evidence(model, r.text) for r in rows})
    publish(WEIGHTS, packed(dict(model, config=report["challenger"])) + "\n", args.check)
    publish(SELECTION, results(report), args.check)
    print(model["rows"], len(model["weights"]), report)
