"""Compare frozen classifiers. Report matched messages separately by source."""
import argparse
import csv
from pathlib import Path
import json

from evaluate import evaluate
from train import RESULTS, publish, results
from v2_data import test_data
from v2_evaluate import compare
from v2_train import WEIGHTS
from v3_data import V3, ARCHIVES, audit, load
from v3_train import ARMS


def measure_group(models, rows, binary=False):
    report, _ = compare(models, rows, binary)
    reference, variant = models
    # Reuse the same features and weights for the fixed-threshold control.
    control = dict(models[variant], cutoff=models[reference]["cutoff"])
    fixed, _ = evaluate(control, rows, binary=True)
    report["atV2Cutoff"] = {k: fixed[k] for k in ("cutoff", "captured", "false", "missed", "held")}
    return report


def review_csv(path, models, groups):
    """Keep source text in its credited file and join by group and ID."""
    with path.open("x", encoding="utf-8", newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow(["group", "id", "expected"] + [
            f"{name}_{key}" for name in models for key in ("top", "decision", "purchase_score")])
        for group, rows in groups.items():
            predictions = [evaluate(model, rows, binary=True)[1] for model in models.values()]
            for row, *items in zip(rows, *predictions, strict=True):
                writer.writerow([group, row.id, row.label] + [
                    value for p in items for value in (p["label"], p["decision"], p["scores"][0])])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--review", type=Path, help="new CSV for reviewing per-message decisions")
    args = parser.parse_args()
    print(audit())
    models = {name: json.loads(path.read_text(encoding="utf-8"))
              for name, path in [("v2", WEIGHTS)] + [(arm, V3 / f"{arm}.json") for arm in ARMS]}
    groups = test_data() | {k: load(k) for k in ("heldout", *ARCHIVES)}
    report = {}
    for name, rows in groups.items():
        # A single-class sample measures sensitivity or false referrals only.
        binary = name == "regression" or len({r.label for r in rows}) == 1
        public = measure_group({"v2": models["v2"], "public": models["public"]}, rows, binary)
        combined = measure_group({"v2": models["v2"], "combined": models["combined"]}, rows, binary)
        summary = {k: public[k] for k in ("v2", "public")}
        summary["combined"] = combined["combined"]
        if len({r.label == "purchase" for r in rows}) == 1:
            for run in summary.values():
                run["precision"] = None
        for arm, measurement in (("public", public), ("combined", combined)):
            summary[arm]["comparedWithV2"] = measurement["changes"]
            summary[arm]["atV2Cutoff"] = measurement["atV2Cutoff"]
        report[name] = summary
        for key, run in summary.items():
            print(name, key, len(rows), {k: run.get(k) for k in
                  ("accuracy", "precision", "recall", "captured", "false", "abstain")})
    publish(RESULTS / "v3_evaluation.json", results(report), args.check)
    if args.review:
        review_csv(args.review, models, groups)


if __name__ == "__main__":
    main()
