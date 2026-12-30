"""Post-freeze analysis of exact proposals, annotation limits and paired uncertainty."""
import argparse
from collections import Counter, defaultdict
import json
from pathlib import Path
from random import Random

from train import RESULTS, publish, results
import v9_data as data
import v9_evaluate as evaluation
from v9_guard import safe_amount
from v9_network import targets
from v7_spans import tokenize

REPORT = RESULTS / "v9_diagnostics.json"


def counts(row, case, arm):
    sent = int(case[arm+"_ready"])
    wrong = [k for k, truth in row.fields().items() if case[k+"_"+arm] != truth]
    right = int(sent and row.ready and not wrong)
    return right, sent, row.ready, right + int(not sent and not row.ready), 1


def intervals(rows, cases, author, reference, candidate, draws=4000):
    # Use identical author draws for both arms, preserving repeated contributions.
    groups = defaultdict(list)
    for r in rows:
        groups[author[r.id]].append(counts(r, cases[r.id], reference) + counts(r, cases[r.id], candidate))
    clusters = [tuple(map(sum, zip(*items))) for items in groups.values()]
    rng = Random(940)

    def metrics(tp, sent, pos, correct, n):
        return dict(precision=tp/sent, recall=tp/pos, f1=2*tp/(sent+pos), accuracy=correct/n)

    differences = defaultdict(list)
    for _ in range(draws):
        pooled = list(map(sum, zip(*rng.choices(clusters, k=len(clusters)))))
        if not all(pooled[i] for i in (1, 2, 6, 7)):
            continue
        before = metrics(*pooled[:5])
        after = metrics(*pooled[5:])
        for k in before:
            differences[k].append(after[k]-before[k])
    limits = {}
    for k, values in differences.items():
        values.sort()
        limits[k] = [values[int(q*(len(values)-1))] for q in (.025, .975)]
    return dict(authors=len(clusters), valid=len(differences["precision"]), draws=draws, difference95=limits)


def diagnose(rows, cases, arm):
    eligible, offered, failures = Counter(), Counter(), []
    for row in rows:
        case = cases[row.id]
        tp, sent, pos, correct, _ = counts(row, case, arm)
        if correct:
            continue
        failures.append(row.id)
        if not pos:
            offered[row.reason if row.event else row.label] += 1
        elif sent:
            wrong = "+".join(k for k, v in row.fields().items() if case[k+"_"+arm] != v)
            eligible["wrong_"+wrong] += 1
        elif not int(case[arm+"_event"]):
            eligible["missed_event"] += 1
        elif arm in evaluation.NEW and not safe_amount(row.text):
            eligible["unsupported_notation"] += 1
        elif not case["item_"+arm] or not case["paid_"+arm] or case["bill_"+arm]:
            eligible["incomplete_fields"] += 1
        else:
            eligible["below_threshold"] += 1
    return dict(eligibleFailures=eligible, ineligibleProposals=offered, errorIds=failures)


def run(directory, check):
    cases = {row["id"]: row for row in data.read_csv(directory / "cases.csv")}
    frozen = json.loads(evaluation.REPORT.read_bytes())
    groups = {}
    for group, split in (("blind9", "blind"), ("public9", "public")):
        rows = data.load(split)
        groups[group] = {}
        for arm in evaluation.NATIVE:
            stats = diagnose(rows, cases, arm)
            target = frozen["extraction"][group][arm]["proposal"]
            if (sum(stats["eligibleFailures"].values()) != target["missed"]
                    or sum(stats["ineligibleProposals"].values()) != target["false"]-target["wrong"]
                    or len(stats["errorIds"]) != target["total"]-target["correct"]):
                raise ValueError(f"Export differs from frozen results for {group} {arm}")
            groups[group][arm] = stats
    author = {r["id"]: r["author_group"] for r in data.read_csv(data.V9 / "credits.csv")}
    diffs = {b+"Minus"+a: intervals(data.load("public"), cases, author, a, b)
             for a, b in (("v8", "v9"), ("control9", "neural9"), ("neural9", "v9"))}
    coverage = {}
    for split in ("train", "dev", "public", "blind"):
        events = [r for r in data.load(split) if r.event]
        stats = {}
        for k, pos in (("item", 4), ("paid", 6), ("bill", 7)):
            filled = [r for r in events if getattr(r, k)]
            skipped = [r for r in filled if targets(r, tokenize(r.text), r)[pos] == -2]
            stats[k] = dict(filled=len(filled), skipped=len(skipped), skippedReady=sum(r.ready for r in skipped))
        coverage[split] = stats
    publish(REPORT, results(dict(groups=groups, publicBootstrap=diffs, coverage=coverage)), check)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    run(args.directory, args.check)
