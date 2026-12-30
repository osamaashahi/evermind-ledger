"""Compare frozen intent classifiers on disjoint evaluation sets. No training or tuning."""
import argparse
from collections import Counter
import csv
from hashlib import sha256
import json
from math import sqrt
from pathlib import Path

from dataset import LABELS
from evaluate import evaluate_vectors
from independent_evaluate import (CUTOFF, MODEL_HASH, load_scores, review, score_all,
                                  unique_rows, validate)
from model import scores
from train import MODEL, RESULTS, packed, publish, results
from v4_data import evaluation_sets
from v4_evaluate import paired, partitions, rates, share
from v5_base import CONTROL, predict
from v5_data import audit, development, load
from v5_specialist import EXPANDED, SPECIALIST, predict as specialize
from v5_train import RECIPE, combine

SNAPSHOT = RESULTS / "v5_scores.jsonl"
REPORT = RESULTS / "v5_evaluation.json"


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def datasets():
    sections = partitions(evaluation_sets(True))
    frozen = load_scores(unique_rows(sections))
    groups = sections["groups"]
    sections["aggregate"]["priorAll"] = sum(groups.values(), [])
    sections["aggregate"]["priorIntents"] = sum(
        (g for g in groups.values() if {r.label for r in g} == set(LABELS)), [])
    groups["unseen"] = load("unseen")
    sections["development"] = development()
    return sections, frozen


def independent(rows, frozen, source, check):
    if source:
        original = source / "model_weights.json"
        if digest(original) != MODEL_HASH:
            raise ValueError("Original submission has changed")
        first, second = predict(source, original, rows), predict(source, CONTROL, rows)
        lines = [packed([r.id, a, b]) for r, a, b in zip(rows, first, second, strict=True)]
    else:
        lines = SNAPSHOT.read_text(encoding="utf-8").splitlines()
    original, retrained = {}, {}
    for row, line in zip(rows, lines, strict=True):
        rid, a, b = json.loads(line)
        if rid != row.id or (rid in frozen and a != frozen[rid]):
            raise ValueError(f"Independent replay mismatch at {row.id}")
        validate(row, a)
        validate(row, b)
        original[rid], retrained[rid] = a, b
    if not frozen.keys() <= original.keys():
        raise ValueError("Missing prior examples")
    if source:
        publish(SNAPSHOT, "\n".join(lines) + "\n", check)
    return original, retrained


def score(rows, a, b):
    v1 = json.loads(MODEL.read_bytes())
    vs, ts = score_all(rows, a)
    vectors = {"v1": {r.id: scores(v1, r.text) for r in rows}, **vs, "retrained": b}
    thresholds = {"v1": v1["cutoff"], **ts, "retrained": CUTOFF}
    recipe = json.loads(RECIPE.read_bytes())
    selection = json.loads((RESULTS / "v5_validation.json").read_bytes())
    if recipe != dict(selection["selected"]["config"], labels=list(LABELS)):
        raise ValueError("Recipe differs from development selection")
    expert = EXPANDED if recipe["expert"] == "expanded" else SPECIALIST
    model = json.loads(expert.read_bytes())
    specialist = {r.id: specialize(model, r.text) for r in rows}
    # In addition to the two standalone models, isolate the specialist's effect
    # at fixed settings and compare with the separately selected simpler blend.
    configs = {"v5": recipe, "removeExpert": dict(recipe, specialist=0),
               "bestSimple": selection["withoutSpecialist"]["config"]}
    for key, config in configs.items():
        vectors[key] = {i: combine(vectors["v4b"][i], b[i], v, v, config)
                        for i, v in specialist.items()}
        thresholds[key] = config["cutoff"]
        for row in rows:
            validate(row, vectors[key][row.id])
    return vectors, thresholds, expert


def wilson(success, count, z=1.959963984540054):
    """Approximate 95% interval. It assumes independent draws, unlike many test sources."""
    if not count:
        return None
    rate = success / count
    center = rate + z*z/(2*count)
    width = z * sqrt((rate*(1-rate) + z*z/(4*count))/count)
    return [round(max(0, min(1, (center + sign*width) / (1 + z*z/count))), 6) for sign in (-1, 1)]


def summarize(rows, values, cutoff, binary):
    vs = [values[r.id] for r in rows]
    stats, predictions = evaluate_vectors(rows, vs, cutoff, binary)
    rates(stats)
    stats["routingAccuracy"] = share(stats["captured"] + stats["held"], len(rows))
    stats["falseByLabel"] = dict(Counter(p["expected"] for p in predictions
                                         if p["expected"] != "purchase" and p["decision"] == "purchase"))
    stats["missedByTop"] = dict(Counter(p["label"] for p in predictions
                                        if p["expected"] == "purchase" and p["decision"] != "purchase"))
    stats["falseAt90"] = sum(row.label != "purchase" and v[0] >= .90 and p["decision"] == "purchase"
                             for row, v, p in zip(rows, vs, predictions, strict=True))
    tp = stats["captured"]
    positives = tp + stats["missed"]
    stats["recallCeilingAtTop"] = share(tp + stats["missedByTop"].get("purchase", 0), positives)
    return stats, predictions


def progress(runs):
    base, candidate = runs["v4b"], runs["v5"]
    reduction = share(base["false"] - candidate["false"], base["false"])
    pos = candidate["captured"] + candidate["missed"]
    needed = (pos * 98 + 99) // 100
    return dict(falseReduction=reduction,
                recallMaintained=candidate["captured"] >= base["captured"],
                matchedIndependent=candidate["captured"] >= runs["independent"]["captured"],
                tpFor98Recall=needed, maxFalseAtThatCount=needed * 2 // 98,
                atLeast98={k: candidate[k] >= .98 for k in
                           ("recall", "precision", "routingAccuracy", "accuracy") if k in candidate})


def compare(sections, vectors, thresholds, expert):
    previous = json.loads((RESULTS / "independent_evaluation.json").read_bytes())
    output = dict(labels=LABELS, modelSha256=MODEL_HASH, retrainedSha256=digest(CONTROL),
                  scoresSha256=digest(SNAPSHOT), specialistSha256=digest(expert),
                  recipeSha256=digest(RECIPE), paired={}, controls={})
    for section, groups in sections.items():
        output[section], output["paired"][section], output["controls"][section] = {}, {}, {}
        for name, rows in groups.items():
            binary = name in {"regression", "oldFixed", "priorAll"} or len({r.label for r in rows}) == 1
            runs, predictions, controls = {}, {}, {}
            for arm, values in vectors.items():
                stats, preds = summarize(rows, values, thresholds[arm], binary)
                original = previous[section].get(name, {}).get(arm, {})
                for key, value in original.items():
                    if key != "logLoss" and value != stats[key]:
                        raise ValueError(f"Changed result {name}/{arm}/{key}")
                table = controls if arm in ("removeExpert", "bestSimple") else runs
                table[arm], predictions[arm] = stats, preds
            output[section][name] = runs
            output["controls"][section][name] = controls
            output["paired"][section][name] = {k: paired(p, predictions["v5"])
                                                for k, p in predictions.items() if k != "v5"}
    targets = {k: progress(runs) for k, runs in
               {**output["aggregate"], "unseen": output["groups"]["unseen"]}.items()}
    blind = output["groups"]["unseen"]["v5"]
    tp = blind["captured"]
    targets["unseen"]["illustrativeWilson95"] = dict(
        precision=wilson(tp, tp + blind["false"]), recall=wilson(tp, tp + blind["missed"]),
        routingAccuracy=wilson(tp + blind["held"], blind["total"]),
        accuracy=wilson(blind["correct"], blind["total"]))
    old = targets["oldFixed"]
    old["met"] = old["recallMaintained"] and old["falseReduction"] >= .25
    targets["recallDrops"] = {
        k: [name for section in ("groups", "subgroups") for name, group in output[section].items()
            if group["v5"]["captured"] < group[k]["captured"]] for k in ("v4b", "independent")}
    output["targets"] = targets
    return output


def summary_csv(path, report, sections, columns):
    metrics = ["total", "cutoff", "captured", "false", "missed", "held", "precision", "recall",
               "falseRate", "routingAccuracy", "accuracy", "abstain", "falseAt90", "recallCeilingAtTop"]
    with path.open("x", encoding="utf-8", newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow(["section", "dataset", "model", *metrics])
        for section in sections:
            for name, runs in report[section].items():
                for arm in columns:
                    writer.writerow([section, name, arm, *(runs[arm].get(k) for k in metrics)])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, help="replay the hash-checked independent predictors")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--review", type=Path, help="write a new nine-model, evaluation-only CSV")
    parser.add_argument("--summary", type=Path, help="write metrics for every view and model to a new CSV")
    args = parser.parse_args()
    audit()
    sections, frozen = datasets()
    rows = unique_rows(sections)
    a, b = independent(rows, frozen, args.source, args.check)
    vectors, thresholds, expert = score(rows, a, b)
    report = compare(sections, vectors, thresholds, expert)
    publish(REPORT, results(report), args.check)
    columns = {k: v for k, v in vectors.items() if k not in ("removeExpert", "bestSimple")}
    if args.summary:
        summary_csv(args.summary, report, sections, columns)
    if args.review:
        review(args.review, sections["groups"], columns, thresholds)
    print("Captured/false", *columns)
    for section in sections:
        for name, runs in report[section].items():
            print(name, *(f"{r['captured']}/{r['false']}" for r in runs.values()))
    print(report["targets"])


if __name__ == "__main__":
    main()
