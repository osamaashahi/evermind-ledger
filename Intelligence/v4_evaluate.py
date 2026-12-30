"""Score the frozen classifiers, with paired comparisons on identical messages."""
import argparse
import json
import math
from pathlib import Path

from evaluate import evaluate
from train import RESULTS, publish, results
from v2_evaluate import share
from v2_train import WEIGHTS
from v3_data import records
from v3_evaluate import review_csv
from v4_data import MODEL, V3, audit, breakdown, evaluation_sets, training_sets

PATHS = {"v2": WEIGHTS, "public": V3 / "public.json", "combined": V3 / "combined.json", "v4": MODEL}


def exact_p(a, b):
    """Exact two-sided McNemar test on discordant pairs, conditional on their count."""
    n = a + b
    return min(1.0, 2 * sum(math.comb(n, i) for i in range(min(a, b) + 1)) / (1 << n))


def paired(before, after):
    gains = losses = prevented = introduced = negatives = 0
    for a, b in zip(before, after, strict=True):
        if (a["id"], a["expected"]) != (b["id"], b["expected"]):
            raise ValueError("Mismatched predictions")
        first, second = a["decision"] == "purchase", b["decision"] == "purchase"
        if a["expected"] == "purchase":
            gains += second and not first
            losses += first and not second
        else:
            negatives += 1
            prevented += first and not second
            introduced += second and not first
    return dict(gainedPurchases=gains, lostPurchases=losses, preventedFalse=prevented,
                introducedFalse=introduced, negativeP=exact_p(prevented, introduced) if negatives else None)


def rates(stats):
    tp, fp = stats["captured"], stats["false"]
    pos, neg = tp + stats["missed"], fp + stats["held"]
    stats.update(total=pos + neg, recall=share(tp, pos), falseRate=share(fp, neg),
                 precision=share(tp, tp + fp) if pos and neg else None)
    if "correct" in stats:
        stats["accuracy"] = share(stats["correct"], pos + neg)
    return stats


def compare(models, rows, binary=False):
    scores, predictions = {}, {}
    for key, model in models.items():
        stats, predictions[key] = evaluate(model, rows, binary=binary)
        scores[key] = rates(stats)
    changes = {k: paired(p, predictions["v4"]) for k, p in predictions.items() if k != "v4"}
    return scores, changes


def report(models, groups):
    original = json.loads((RESULTS / "v3_evaluation.json").read_text(encoding="utf-8"))
    if set(original) != set(groups) - {"blind"}:
        raise ValueError("Expected all original groups and the separate blind test")
    old = sum((rows for k, rows in groups.items() if k != "blind"), [])
    slices = breakdown()
    prices = records("language")
    for status in ("stated", "missing"):
        slices["language_" + status] = [r for r, fields in zip(groups["language"], prices, strict=True)
                                        if fields["purchase_price"] == status]
    development = training_sets()[-1]
    output = {"paired": {}}
    for section, data in (("groups", groups), ("subgroups", slices), ("development", development),
                          ("aggregate", {"oldFixed": old})):
        table = output[section] = {}
        diffs = output["paired"][section] = {}
        for name, rows in data.items():
            binary = name in ("regression", "oldFixed") or len({r.label for r in rows}) == 1
            table[name], diffs[name] = compare(models, rows, binary)
            if name in original:
                for arm, prior in original[name].items():
                    for key in ("captured", "false", "held", "missed", "correct", "cutoff", "abstain"):
                        if table[name][arm].get(key) != prior.get(key):
                            raise ValueError(f"Changed prior result for {name}/{arm}/{key}")
    fixed = output["aggregate"]["oldFixed"]
    v3, v4 = fixed["combined"], fixed["v4"]
    if v4["total"] != 2708:
        raise ValueError("Unexpected fixed benchmark size")
    reduced = v4["false"] * 4 <= v3["false"] * 3
    matched = v4["captured"] >= v3["captured"]
    drops = [name for name, group in (output["groups"] | output["subgroups"]).items()
             if name != "blind" and group["v4"]["captured"] < group["combined"]["captured"]]
    output["target"] = dict(falseReduction=share(v3["false"] - v4["false"], v3["false"]),
                            recallMaintained=matched, met=reduced and matched, recallDrops=drops)
    # A diagnostic at V3's threshold distinguishes score changes from moving the cutoff.
    control = dict(models["v4"], cutoff=v3["cutoff"])
    output["v4AtV3Cutoff"] = {
        name: rates(evaluate(control, rows, binary=True)[0]) for name, rows in
        (("oldFixed", old), ("blind", groups["blind"]))
    }
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--review", type=Path, help="new CSV of per-message decisions and purchase scores")
    args = parser.parse_args()
    print(audit())
    models = {key: json.loads(path.read_text(encoding="utf-8")) for key, path in PATHS.items()}
    groups = evaluation_sets()
    summary = report(models, groups)
    publish(RESULTS / "v4_evaluation.json", results(summary), args.check)
    print("Captured / false referrals in model order", *models)
    for section in ("aggregate", "groups", "subgroups", "development"):
        for name, runs in summary[section].items():
            print(name, *(f"{r['captured']}/{r['false']}" for r in runs.values()))
    print("Target", summary["target"])
    if args.review:
        review_csv(args.review, models, groups)


if __name__ == "__main__":
    main()
