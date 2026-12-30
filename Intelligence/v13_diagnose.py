"""Post-freeze diagnostics, including sensitivity to a second blind AI reading."""
import argparse
from collections import Counter
import json
from pathlib import Path

from train import RESULTS, publish, results
from v7_data import NUM
from v7_metrics import metric
from v9_data import read_csv
from v9_diagnose import intervals
from v9_guard import safe_amount
from v12_candidates import supported
from v10_diagnose import payload
import v13_data as data
import v13_evaluate as evaluation

REPORT = RESULTS / "v13_diagnostics.json"
READING = RESULTS / "v13_second_read.csv"


def proposal(row, c, arm):
    return payload(row, c, arm) if int(c[arm+"_ready"]) else None


def category(row, c, arm):
    proposed = proposal(row, c, arm)
    if not row.ready:
        if not proposed:
            return "correctHold"
        return "false_"+(getattr(row, "reason", "") or "incomplete" if row.event else row.label)
    if proposed:
        return "exact" if proposed == row.fields() else "wrong_"+"_".join(
            k for k, v in row.fields().items() if proposed[k] != v)
    if not int(c[arm+"_event"]):
        return "eventMissed"
    if arm in (*evaluation.NEW, *evaluation.twelve.NEW) and not supported(row.text):
        return "unsupportedNumber"
    if arm in ("v9", "v10", "hybrid11") and not safe_amount(row.text):
        return "unsupportedNumber"
    return "review"


def compare(rows, cases, arm, reference="hybrid12"):
    counts, gains, losses = Counter(), Counter(), Counter()
    overcharged = unsupported = 0
    for r in rows:
        c = cases[r.id]
        a, b = category(r, c, reference), category(r, c, arm)
        counts[b] += 1
        p = proposal(r, c, arm)
        if p:
            overcharged += bool(r.bill and p["paid"] == r.bill)
            unsupported += not r.paid
        if a in ("exact", "correctHold") and a != b:
            losses[b] += 1
        if b in ("exact", "correctHold") and a != b:
            gains[a] += 1
    return dict(total=len(rows), outcomes=counts, groupTotalProposed=overcharged,
                noPersonalAmountProposed=unsupported, recovered=gains, lost=losses)


def second_read(rows, cases):
    lookup = {r.id: r for r in rows}
    second, excluded = {}, []
    for entry in read_csv(READING):
        key = entry["id"]
        r = lookup[key]
        if (key in second or not entry["item"] or entry["item"] not in r.text
                or entry["paid"] not in NUM.findall(r.text)):
            raise ValueError(f"Invalid second reading at {key}")
        # Apply the same one-number policy as the primary task even if
        # the independent reader considered extra digits descriptive.
        if len(NUM.findall(r.text)) != 1:
            excluded.append(key)
            continue
        second[key] = dict(item=entry["item"], paid=entry["paid"], bill="")
    first = {r.id: r.fields() for r in rows if r.ready}
    both = first.keys() & second.keys()
    agree = {k for k in lookup if first.get(k) == second.get(k)}

    def score(keys):
        return {arm: metric((second.get(k), proposal(lookup[k], cases[k], arm)) for k in keys)
                for arm in evaluation.NATIVE}

    return dict(total=len(rows), primary=len(first), secondary=len(second), excluded=excluded, both=len(both),
                exactBoth=len(both & agree), disagreementIds=sorted(lookup.keys()-agree),
                versusSecondary=score(lookup), unanimousOnly=score(sorted(agree)))


def overrides(rows, cases):
    """Extra proposals versus the identical hybrid with a mandatory event gate."""
    outcomes = Counter()
    for r in rows:
        c = cases[r.id]
        new, gated = proposal(r, c, "hybrid13"), proposal(r, c, "gated13")
        if int(c["hybrid12_event"]):
            if new != gated:
                raise ValueError("Different proposal above the gate")
        elif gated:
            raise ValueError("Gated control accepted an undetected event")
        elif new:
            outcomes[category(r, c, "hybrid13")] += 1
    return outcomes


def run(directory, check):
    cases = {r["id"]: r for r in read_csv(directory/"cases.csv")}
    frozen = json.loads(evaluation.REPORT.read_bytes())
    sections = evaluation.datasets(None, True)[0]
    gold = evaluation.seven.annotate(sections)
    if set(cases) != {r.id for r in evaluation.unique_rows(sections)}:
        raise ValueError("Unexpected case membership")
    groups, rescued = {}, {}
    for name, rows in (sections["groups"] | sections["subgroups"] | sections["aggregate"]).items():
        if name not in ("allLayered12", "allPublic12", "allLayered13", "allPublic13", "public13"):
            continue
        examples = [gold[r.id] for r in rows]
        groups[name] = {}
        rescued[name] = overrides(examples, cases)
        for arm in evaluation.NATIVE:
            stats = compare(examples, cases, arm)
            summary = frozen["extraction"][name][arm]["proposal"]
            if (stats["outcomes"]["exact"] != summary["captured"]
                    or stats["outcomes"]["correctHold"] != summary["held"]
                    or metric((r.fields() if r.ready else None, proposal(r, cases[r.id], arm))
                              for r in examples) != summary):
                raise ValueError(f"Changed CSV results for {arm} on {name}")
            groups[name][arm] = stats
    public = data.load("public")
    authors = {r["id"]: r["author_group"] for r in data.credits()}
    diffs = {b+"Minus"+a: intervals(public, cases, authors, a, b)
             for a, b in (("v9", "hybrid13"), ("hybrid12", "hybrid13"),
                          ("control13", "hybrid13"), ("gated13", "hybrid13"))}
    diagnostics = dict(groups=groups, overrides=rescued, publicBootstrap=diffs,
                       secondReading=second_read(public, cases))
    publish(REPORT, results(diagnostics), check)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    run(args.directory, args.check)
