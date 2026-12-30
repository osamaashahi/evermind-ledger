"""Post-freeze failure analysis. Keep test labels out of model selection."""
import argparse
from collections import Counter
import csv
import json
from pathlib import Path

from train import RESULTS, publish, results
import v8_data as data
import v8_evaluate as evaluation
import v8_rank

REPORT = RESULTS / "v8_diagnostics.json"


def diagnose(rows, cases, generator):
    ranks, offered, errors, held = Counter(), Counter(), Counter(), Counter()
    eligible, possible, failed = [], [], []
    for row in rows:
        c = cases[row.id]
        proposal = bool(int(c["v8_ready"]))
        if not row.ready:
            if proposal:
                offered[row.reason if row.event else row.label] += 1
                failed.append(row.id)
            continue
        eligible.append(row.id)
        tokens, _, options = v8_rank.shortlist(generator, row.text)
        items = [row.text[tokens[i][1]:tokens[j][2]] for i, j, _ in options[0][1:]]
        if row.item in items:
            ranks[str(items.index(row.item)+1)] += 1
            possible.append(row.id)
        else:
            ranks["absent"] += 1
        if not proposal:
            held[c["v8_reason"]] += 1
        wrong = "+".join(k for k in row.fields() if c[k+"_v8"] != getattr(row, k))
        if not proposal or wrong:
            failed.append(row.id)
            errors[("offered_" if proposal else "held_") + (wrong or "correct_fields")] += 1
    return dict(eligible=len(eligible), eligibleFailures=errors, ineligibleProposals=offered,
                proposedItemRankBeforeJointSelection=ranks, availableItems=len(possible),
                heldReasons=held, errorIds=failed)


def run(directory, check):
    with (directory / "cases.csv").open(encoding="utf-8", newline="") as f:
        cases = {row["id"]: row for row in csv.DictReader(f)}
    model = json.loads(v8_rank.SPANS.read_bytes())
    frozen = json.loads(evaluation.REPORT.read_bytes())
    report = {}
    for group, split in (("blind8", "blind"), ("archive", "archive")):
        stats = diagnose(data.load(split), cases, model)
        target = frozen["extraction"][group]["v8"]["proposal"]
        if (sum(stats["eligibleFailures"].values()) != target["missed"]
                or sum(stats["ineligibleProposals"].values()) != target["false"]-target["wrong"]
                or len(stats["errorIds"]) != target["total"]-target["correct"]):
            raise ValueError("Case files and frozen evaluation disagree")
        report[group] = stats
        print(group, stats)
    publish(REPORT, results(report), check)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    run(args.directory, args.check)
