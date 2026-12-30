"""Post-evaluation diagnostics only. No model, ordering, cutoff or label changes."""
import argparse
from collections import Counter
import csv
import json
from pathlib import Path

from train import RESULTS, publish, results
import v7_data as data
import v7_spans as spans
import v7_evaluate as replay

REPORT = RESULTS / "v7_diagnostics.json"


def position(text, target, model):
    ctx = spans.context(text, model["common"])
    w = model["item"]["weights"]
    # Rank only actual candidate strings, ignoring abstention and all other gates.
    options = [(sum(w.get(k, 0.)*v for k, v in sorted(f.items())), text[i:j])
               for (i, j), f in spans.candidates(ctx, True)]
    options.sort(key=lambda x: -x[0])
    return next((i for i, (_, s) in enumerate(options, 1) if s == target), None)


def diagnose(rows, cases, model):
    proposed, withheld, wrong, ranks = Counter(), Counter(), Counter(), Counter()
    eligible, held, incorrect = [], [], []
    shared = Counter()
    for r in rows:
        c = cases[r.id]
        out = {k: c[k+"_predicted"] for k in data.FIELDS}
        if r.reason == "share":
            shared["count"] += 1
            shared["known"] += int(bool(r.paid))
            shared["exactKnown"] += int(bool(r.paid) and r.paid == out["paid"])
            shared["spurious"] += int(not r.paid and bool(out["paid"]))
        if r.ready:
            eligible.append(r)
            p = position(r.text, r.item, model)
            ranks["unavailable" if p is None else str(p)] += 1
            if not int(c["v7_ready"]):
                withheld[c["reason"]] += 1
                held.append(r.id)
                continue
        if int(c["v7_ready"]):
            if not r.ready:
                proposed[r.reason if r.event else r.label] += 1
                incorrect.append(r.id)
            elif out != r.fields():
                wrong["+".join(k for k in data.FIELDS if out[k] != getattr(r, k))] += 1
                incorrect.append(r.id)

    return dict(eligible=len(eligible), itemRank=ranks,
                itemInTopThree=sum(ranks[str(k)] for k in range(1, 4)),
                ineligibleProposed=proposed, eligibleWithWrongFields=wrong, shared=shared,
                eligibleHeld=withheld, incorrectProposalIds=incorrect, withheldIds=held)


def run(directory, check):
    with (directory / "cases.csv").open(encoding="utf-8", newline="") as f:
        cases = {r["id"]: r for r in csv.DictReader(f)}
    model = json.loads(spans.SPANS.read_bytes())
    summary = json.loads(replay.REPORT.read_bytes())
    report = {}
    for split, name in (("blind", "blind7"), ("dev", "dev7")):
        stats = diagnose(data.load(split), cases, model)
        expected = summary["extraction"][name]["proposal"]
        if (expected["wrong"] != sum(stats["eligibleWithWrongFields"].values())
                or expected["false"] != len(stats["incorrectProposalIds"])
                or expected["missed"] != len(stats["withheldIds"]) + expected["wrong"]):
            raise ValueError("Case review diverged from the frozen report")
        report[name] = stats
    publish(REPORT, results(report), check)
    print(report["blind7"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="output directory of v7_evaluate.py --export")
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    run(args.directory, args.check)
