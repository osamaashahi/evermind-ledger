"""Use only the three development sets to choose pooling weights and a global cutoff."""
import argparse
import json
import math
from pathlib import Path

from dataset import LABELS
from model import probabilities, scores
from train import RESULTS, publish, results, routing, top
from v4_data import FOLLOWUP
from v5_base import CONTROL, predict
from v5_data import V5, development
from v5_specialist import EXPANDED, SPECIALIST, INDICES, predict as specialize

RECIPE = V5 / "recipe.json"
CUTOFFS = [i / 100 for i in range(10, 100)]


def pool(a, b, fraction, method):
    if fraction == 0:
        return list(a)
    if fraction == 1:
        return list(b)
    if method == "linear":
        return [(1-fraction)*x + fraction*y for x, y in zip(a, b, strict=True)]
    return probabilities([(1-fraction)*math.log(max(x, 1e-10)) + fraction*math.log(max(y, 1e-10))
                          for x, y in zip(a, b, strict=True)])


def combine(lexical, retrained, initial, expanded, recipe):
    # Preserve probability mass for corrections, plans, refunds, denials and questions.
    base = pool(lexical, retrained, recipe["retrained"], recipe["method"])
    strength = recipe["specialist"]
    if strength:
        specialist = expanded if recipe["expert"] == "expanded" else initial
        if recipe["mode"] == "reduce":
            # Only move mass away from purchase when a rival is better supported.
            # Stronger disagreement moves more mass. Preserve all unrelated scores.
            winner = max(range(len(specialist)), key=specialist.__getitem__)
            if winner:
                ratio = specialist[0] / specialist[winner]
                transfer = strength * (1 - ratio) * base[0]
                base[0] -= transfer
                base[INDICES[winner]] += transfer
            return base
        mass = sum(base[i] for i in INDICES)
        if mass > 0:
            conditional = [base[i] / mass for i in INDICES]
            selected = pool(conditional, specialist, strength, recipe["method"])
            for i, value in zip(INDICES, selected, strict=True):
                base[i] = mass * value
    return base


def rank(group_counts, floors, correct):
    shortfall = sum(max(0, floors[k] - v["captured"]) for k, v in group_counts.items())
    return (shortfall, sum(v["false"] for v in group_counts.values()),
            -sum(v["captured"] for v in group_counts.values()), -correct)


def trial(dev, outputs, floors, recipe):
    correct = 0
    winners = {}
    for name, rows in dev.items():
        winners[name] = []
        for row in rows:
            v = combine(*outputs[row.id], recipe)
            label = top(v)
            correct += label == row.label
            if label == "purchase":
                winners[name].append((v[0], row.label == "purchase"))
    best = None
    for cutoff in CUTOFFS:
        counts = {}
        for k, eligible in winners.items():
            tp = fp = 0
            for score, is_purchase in eligible:
                if score >= cutoff:
                    tp += is_purchase
                    fp += not is_purchase
            counts[k] = dict(captured=tp, false=fp)
        key = rank(counts, floors, correct)
        if best is None or key < best[0]:
            best = (key, dict(recipe, cutoff=cutoff), counts, correct)
    return best


def select(dev, outputs):
    floors = {k: routing(rows, [outputs[r.id][0] for r in rows], 0.70)["captured"]
              for k, rows in dev.items()}
    floors["original"] = max(80, floors["original"])
    trials = []
    for method in ("linear", "log"):
        for independent in (0, .25, .50, .75, 1):
            arms = [] if method == "log" and independent in (0, 1) else [("none", "none", 0)]
            for expert in ("initial", "expanded"):
                arms.extend((expert, "pool", beta) for beta in (.2, .4, .6))
                arms.extend((expert, "reduce", beta) for beta in (.5, 1))
            for expert, mode, weight in arms:
                recipe = dict(method=method, retrained=independent, specialist=weight,
                              expert=expert, mode=mode)
                key, config, counts, correct = trial(dev, outputs, floors, recipe)
                trials.append(dict(config=config, bySet=counts, correct=correct,
                                   shortfall=key[0], false=key[1], captured=-key[2]))
    trials.sort(key=lambda t: (t["shortfall"], t["false"], -t["captured"], -t["correct"]))
    report = dict(floors=floors, trials=trials, selected=trials[0],
                  withoutSpecialist=next(t for t in trials if not t["config"]["specialist"]),
                  withSpecialist=next(t for t in trials if t["config"]["specialist"]))
    return trials[0]["config"], report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    dev = development()
    rows = sum(dev.values(), [])
    retrained = predict(args.source, CONTROL, rows)
    lexical = json.loads(FOLLOWUP.read_bytes())
    specialist = json.loads(SPECIALIST.read_bytes())
    expanded = json.loads(EXPANDED.read_bytes())
    outputs = {r.id: (scores(lexical, r.text), v, specialize(specialist, r.text), specialize(expanded, r.text))
               for r, v in zip(rows, retrained, strict=True)}
    config, report = select(dev, outputs)
    print("Development floors", report["floors"])
    for key in ("withoutSpecialist", "withSpecialist", "selected"):
        print(key, report[key])
    publish(RECIPE, results(dict(config, labels=LABELS)), args.check)
    publish(RESULTS / "v5_validation.json", results(report), args.check)


if __name__ == "__main__":
    main()
