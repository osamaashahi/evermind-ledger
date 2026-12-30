"""Secondary label agreement, V10 failure breakdown and author-paired uncertainty after freeze."""
import argparse
from collections import Counter
import json
from pathlib import Path

from train import RESULTS, publish, results
from v7_data import FIELDS, NUM
from v7_metrics import metric
from v7_spans import tokenize
from v9_diagnose import intervals
from v9_guard import safe_amount
from v9_network import targets as old_targets
import v10_data as data
import v10_evaluate as evaluation
from v10_network import targets

REPORT = RESULTS / "v10_diagnostics.json"
READING = data.ROOT / "Results" / "v10_second_read.csv"


def payload(r, case, arm):
    result = {}
    for field in FIELDS:
        span = case[field+"_"+arm+"_offsets"]
        if span:
            start, end = map(int, span.split(":"))
            result[field] = r.text[start:end]
        else:
            result[field] = ""
    return result


def diagnose(rows, cases, arm):
    failed, extra, errors = [], Counter(), Counter()
    copied = unsupported = 0
    for r in rows:
        c = cases[r.id]
        if not int(c[arm+"_ready"]):
            if not r.ready:
                continue
            spans = payload(r, c, arm)
            if not int(c[arm+"_event"]):
                errors["event"] += 1
            elif arm in (*evaluation.NEW, *evaluation.nine.NEW) and not safe_amount(r.text):
                errors["unsupportedNotation"] += 1
            elif not spans["item"] or not spans["paid"] or spans["bill"]:
                errors["missingOrShared"] += 1
            else:
                errors["confidence"] += 1
        else:
            spans = payload(r, c, arm)
            if not r.ready:
                extra[r.reason if r.event else r.label] += 1
                unsupported += not r.paid
            else:
                copied += spans["paid"] == r.paid
                if spans == r.fields():
                    continue
                errors["wrong_"+"_".join(k for k in FIELDS if spans[k] != getattr(r, k))] += 1
        failed.append(r.id)
    return dict(missed=errors, ineligibleProposals=extra, eligibleWithCorrectAmount=copied,
                proposalsWithoutPersonalAmount=unsupported, errorIds=failed)


def second_read(rows, cases):
    """A different reader labeled only clear eligible cases from ID + text."""
    eligible = {}
    by_id = {r.id: r for r in rows}
    for ref in data.read_csv(READING):
        key = ref["id"]
        r = by_id[key]
        if (key in eligible or not ref["item"] or ref["item"] not in r.text
                or NUM.findall(r.text) != [ref["paid"]]):
            raise ValueError(f"Invalid secondary reading at {key}")
        eligible[key] = dict(item=ref["item"], paid=ref["paid"], bill="")
    primary = {r.id: r.fields() for r in rows if r.ready}
    both = eligible.keys() & primary.keys()
    scores = {}
    for arm in evaluation.NATIVE:
        scores[arm] = metric((eligible.get(r.id), payload(r, cases[r.id], arm)
                              if int(cases[r.id][arm+"_ready"]) else None) for r in rows)
    return dict(total=len(rows), primary=len(primary), secondary=len(eligible), both=len(both),
                exactBoth=sum(primary[k] == eligible[k] for k in both),
                disagreementIds=sorted(k for k in by_id if primary.get(k) != eligible.get(k)),
                versusSecondary=scores)


def coverage(rows):
    items = [r for r in rows if r.item]
    result = dict(items=len(items), ready=sum(r.ready for r in items))
    for name, match in (("v9", old_targets), ("v10", targets)):
        missing = [r for r in items if match(r, tokenize(r.text), r)[4] == -2]
        result[name] = dict(skipped=len(missing), skippedReady=sum(r.ready for r in missing))
    return result


def run(directory, check):
    cases = {r["id"]: r for r in data.read_csv(directory/"cases.csv")}
    frozen = json.loads(evaluation.REPORT.read_bytes())
    groups = {}
    for name, split in (("blind10", "blind"), ("public10", "public")):
        rows = data.load(split)
        groups[name] = {}
        for arm in evaluation.NATIVE:
            stats = diagnose(rows, cases, arm)
            summary = frozen["extraction"][name][arm]["proposal"]
            if (sum(stats["missed"].values()) != summary["missed"]
                    or sum(stats["ineligibleProposals"].values()) != summary["false"]-summary["wrong"]
                    or len(stats["errorIds"]) != summary["total"]-summary["correct"]):
                raise ValueError(f"Changed exported scores for {arm} on {name}")
            groups[name][arm] = stats
    public = data.load("public")
    authors = {r["id"]: r["author_group"] for r in data.read_csv(data.V10/"credits.csv")}
    diffs = {b+"Minus"+a: intervals(public, cases, authors, a, b)
             for a, b in (("v9", "v10"), ("control10", "neural10"), ("neural10", "v10"))}
    stats = {k: coverage(data.load(k)) for k in ("public", "dev", "train", "blind")}
    stats["priorPublicTraining"] = coverage(data.v9_data.load("train"))
    publish(REPORT, results(dict(groups=groups, publicBootstrap=diffs, coverage=stats,
                                 secondReading=second_read(public, cases))), check)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    run(args.directory, args.check)
