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
from v4_data import FOLLOWUP, MODEL, V3, audit, breakdown, evaluation_sets, training_sets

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


def compare(models, rows, binary=False, candidate="v4"):
    scores, predictions = {}, {}
    for key, model in models.items():
        stats, predictions[key] = evaluate(model, rows, binary=binary)
        scores[key] = rates(stats)
    changes = {k: paired(p, predictions[candidate]) for k, p in predictions.items() if k != candidate}
    return scores, changes


def partitions(groups):
    """Keep overlapping diagnostics and both blind groups out of the fixed total."""
    separate = {"blind", "followup"}
    old = sum((rows for k, rows in groups.items() if k not in separate), [])
    slices = breakdown()
    prices = records("language")
    for status in ("stated", "missing"):
        slices["language_" + status] = [r for r, fields in zip(groups["language"], prices, strict=True)
                                        if fields["purchase_price"] == status]
    development = training_sets()[-1]
    return dict(groups=groups, subgroups=slices, development=development, aggregate={"oldFixed": old})


def report(models, groups, candidate="v4"):
    original = json.loads((RESULTS / "v3_evaluation.json").read_text(encoding="utf-8"))
    separate = {"blind", "followup"} if candidate == "v4b" else {"blind"}
    if set(groups) != set(original) | separate:
        raise ValueError("Expected all original groups and the separate blind test")
    output = {"paired": {}}
    sections = partitions(groups)
    for section, data in sections.items():
        table = output[section] = {}
        diffs = output["paired"][section] = {}
        for name, rows in data.items():
            binary = name in ("regression", "oldFixed") or len({r.label for r in rows}) == 1
            table[name], diffs[name] = compare(models, rows, binary, candidate)
            if name in original:
                for arm, prior in original[name].items():
                    for key in ("captured", "false", "held", "missed", "correct", "cutoff", "abstain"):
                        if table[name][arm].get(key) != prior.get(key):
                            raise ValueError(f"Changed prior result for {name}/{arm}/{key}")
    fixed = output["aggregate"]["oldFixed"]
    v3, run = fixed["combined"], fixed[candidate]
    if run["total"] != 2708:
        raise ValueError("Unexpected fixed benchmark size")
    reduced = run["false"] * 4 <= v3["false"] * 3
    matched = run["captured"] >= v3["captured"]
    drops = [name for name, group in (output["groups"] | output["subgroups"]).items()
             if name not in separate and group[candidate]["captured"] < group["combined"]["captured"]]
    output["target"] = dict(falseReduction=share(v3["false"] - run["false"], v3["false"]),
                            recallMaintained=matched, met=reduced and matched, recallDrops=drops)
    # A diagnostic at V3's threshold distinguishes score changes from moving the cutoff.
    old = sections["aggregate"]["oldFixed"]
    control = dict(models[candidate], cutoff=v3["cutoff"])
    output[candidate + "AtV3Cutoff"] = {
        name: rates(evaluate(control, rows, binary=True)[0]) for name, rows in
        {"oldFixed": old, **{k: groups[k] for k in sorted(separate)}}.items()
    }
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--review", type=Path, help="new CSV of per-message decisions and purchase scores")
    parser.add_argument("--followup", action="store_true", help="add V4B and the second blind group")
    args = parser.parse_args()
    print(audit(args.followup))
    name = "v4b" if args.followup else "v4"
    paths = PATHS | ({"v4b": FOLLOWUP} if args.followup else {})
    models = {key: json.loads(path.read_text(encoding="utf-8")) for key, path in paths.items()}
    groups = evaluation_sets(args.followup)
    summary = report(models, groups, name)
    if args.followup:
        frozen = json.loads((RESULTS / "v4_evaluation.json").read_text(encoding="utf-8"))
        for section in ("aggregate", "groups", "subgroups", "development"):
            for group, runs in frozen[section].items():
                for arm, stats in runs.items():
                    if summary[section][group][arm] != stats:
                        raise ValueError(f"Changed V4 result for {group}/{arm}")
    publish(RESULTS / f"{name}_evaluation.json", results(summary), args.check)
    print("Captured / false referrals in model order", *models)
    for section in ("aggregate", "groups", "subgroups", "development"):
        for name, runs in summary[section].items():
            print(name, *(f"{r['captured']}/{r['false']}" for r in runs.values()))
    print("Target", summary["target"])
    if args.review:
        review_csv(args.review, models, groups)


if __name__ == "__main__":
    main()
