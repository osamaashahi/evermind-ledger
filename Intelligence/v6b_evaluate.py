"""Compare frozen V6 and V6B verification eligibility. Their other decisions are identical."""
import argparse
import csv
import json
from pathlib import Path

from independent_evaluate import MODEL_HASH, validate
from train import RESULTS, packed, publish, results
from v4_evaluate import paired
from v5_base import CONTROL, predict
from v5_evaluate import digest, summarize
from v6_data import read
import v6_evaluate as original
from v6_model import NB, RECIPE
from v6b import WEIGHTS, audit, evidence, refine

SCORES = RESULTS / "v6b_scores.jsonl"
REPORT = RESULTS / "v6b_evaluation.json"


def replay(rows, source, check):
    if source:
        path = source / "model_weights.json"
        if digest(path) != MODEL_HASH:
            raise ValueError("Original weights changed")
        arrays = [predict(source, model, rows) for model in (path, CONTROL, NB)]
        lines = [packed([r.id, *vs]) for r, *vs in zip(rows, *arrays, strict=True)]
        publish(SCORES, "\n".join(lines) + "\n", check)
    vectors = [{}, {}, {}]
    for r, line in zip(rows, SCORES.read_text().splitlines(), strict=True):
        key, *scores = json.loads(line)
        if key != r.id:
            raise ValueError("Changed follow-up order")
        for channel, v in zip(vectors, scores, strict=True):
            validate(r, v)
            channel[key] = v
    return vectors


def evaluate(source, check, review=None):
    audit()
    sections, old_a, old_b = original.datasets()
    previous = original.unique_rows(sections)
    old_m = original.replay(previous, old_a, old_b, None, True)
    rows = read("followup")
    a, b, m = replay(rows, source, check)
    groups = sections["groups"]
    older = sum((groups[k] for k in original.OLDER), [])
    blind, dev = groups["blind6"], sections["development"]["layeredDev"]
    all_rows = older + blind + dev + rows
    recipe = json.loads(RECIPE.read_bytes())
    model = json.loads(WEIGHTS.read_bytes())
    adjusted = dict(recipe, ready=model["config"])
    vs, ts, base, _ = original.score(all_rows, old_a | a, old_b | b, old_m | m, recipe)
    updated = {r.id: refine(base[r.id], evidence(model, r.text), model["config"]) for r in all_rows}
    table = {k: summarize(rows, v, ts[k], False)[0] for k, v in vs.items()}
    result = dict(scoresSha256=digest(SCORES), evidenceSha256=digest(WEIGHTS),
                  intent=table, layers={}, earlierReviews={})
    frozen = json.loads(original.REPORT.read_bytes())
    for key, cases in (("blind6b", rows), ("blind6", blind), ("layeredDev", dev)):
        truth = {r.id: {k: getattr(r, k) for k in original.TASKS} for r in cases}
        old = original.layer_metrics(cases, truth, base, recipe)
        new = original.layer_metrics(cases, truth, updated, adjusted)
        if old["event"] != new["event"] or (key in frozen["layers"] and frozen["layers"][key] != old):
            raise ValueError("Baseline changed")
        def labels(scores):
            return [dict(id=r.id, expected="purchase" if r.ready else "hold",
                         decision="purchase" if scores[r.id]["ready"] else "hold") for r in cases]
        result["layers"][key] = dict(v6=old, v6b=new, paired=paired(labels(base), labels(updated)))
    if original.reviews(groups, base, recipe) != frozen["earlierReviews"]:
        raise ValueError("Changed earlier ratings")
    result["earlierReviews"] = original.reviews(groups, updated, adjusted)
    publish(REPORT, results(result), check)
    if review:
        with review.open("x", encoding="utf-8", newline="") as f:
            writer = csv.writer(f, lineterminator="\n")
            writer.writerow(["dataset", "id", "event_expected", "ready_expected", "event", "v6_ready",
                             "v6b_ready", "v6_score", "v6b_score"])
            for key, cases in (("blind6b", rows), ("blind6", blind), ("earlierReviews", older)):
                for r in cases:
                    x, y = base[r.id], updated[r.id]
                    writer.writerow([key, r.id, getattr(r, "event", ""), getattr(r, "ready", ""), int(x["event"]),
                                     int(x["ready"]), int(y["ready"]), x["readyScore"], y["readyScore"]])
    for name, group in result["layers"].items():
        print(name, *(f"{k} {group[k]['ready']['captured']}/{group[k]['ready']['false']}"
                      for k in ("v6", "v6b")))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--review", type=Path)
    args = parser.parse_args()
    evaluate(args.source, args.check, args.review)
