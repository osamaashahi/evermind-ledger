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
import v12_data as data
import v12_evaluate as evaluation

REPORT = RESULTS / "v12_diagnostics.json"
READING = RESULTS / "v12_second_read.csv"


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
    if arm in evaluation.NEW and not supported(row.text):
        return "unsupportedNumber"
    if arm in ("v9", "v10", "hybrid11") and not safe_amount(row.text):
        return "unsupportedNumber"
    return "review"


def compare(rows, cases, arm, reference="hybrid11"):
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


def assess_items(rows, cases, diagnostics, review):
    """Only compare names when both records agree on eligibility and all monetary fields."""
    from random import Random
    import csv

    rng = Random(1217)
    claims = []
    for r in rows:
        p = proposal(r, cases[r.id], "hybrid12")
        if (not r.ready or not p or p["item"] == r.item or
                (p["paid"], p["bill"]) != (r.paid, r.bill)):
            continue
        labels = [r.item, p["item"]]
        rng.shuffle(labels)
        claims.append([r.id, r.text, *labels])
    rng.shuffle(claims)
    # At most 100 cases sampled in deterministic order. Readers receive
    # neither model identities nor which of the strings is the reference.
    claims = claims[:100]
    if review:
        with review.open("x", encoding="utf8", newline="") as stream:
            w = csv.writer(stream, lineterminator="\n")
            w.writerow(["id", "message", "A", "B"])
            w.writerows(claims)
        return
    ids = {r[0] for r in claims}
    readers = []
    for name in ("a", "b"):
        source = read_csv(RESULTS/("v12_items_"+name+".csv"))
        verdict = {r["id"]: r["judgment"] for r in source}
        if (ids != verdict.keys() or len(source) != len(ids)
                or set(verdict.values())-{"same", "different", "uncertain"}):
            raise ValueError("Invalid item reading")
        readers.append(verdict)
    a, b = readers
    same = sum(a[k] == b[k] == "same" for k in ids)
    diagnostics["itemSensitivity"] = dict(
        reviewed=len(ids), agreement=sum(a[k] == b[k] for k in ids), same=same,
        outcomes=Counter(a[k]+"_"+b[k] for k in sorted(ids)),
        unanimousNamesOnly=metric((r.fields() if r.ready else None,
                                   r.fields() if a.get(r.id) == b.get(r.id) == "same"
                                   else proposal(r, cases[r.id], "hybrid12")) for r in rows))


def run(directory, check, review=None):
    cases = {r["id"]: r for r in read_csv(directory/"cases.csv")}
    frozen = json.loads(evaluation.REPORT.read_bytes())
    sections = evaluation.datasets(None, True)[0]
    gold = evaluation.seven.annotate(sections)
    if set(cases) != {r.id for r in evaluation.unique_rows(sections)}:
        raise ValueError("Unexpected case membership")
    groups = {}
    for name, rows in (sections["groups"] | sections["subgroups"] | sections["aggregate"]).items():
        if name not in ("allLayered11", "allPublic11", "allLayered12", "allPublic12", "public12"):
            continue
        examples = [gold[r.id] for r in rows]
        groups[name] = {}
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
    authors = {r["id"]: r["author_group"] for r in read_csv(data.V12/"credits.csv")}
    diffs = {b+"Minus"+a: intervals(public, cases, authors, a, b)
             for a, b in (("v9", "hybrid12"), ("hybrid11", "hybrid12"), ("control12", "verified12"))}
    full = [gold[r.id] for r in sections["aggregate"]["allLayered12"]]
    diagnostics = dict(groups=groups, publicBootstrap=diffs, secondReading=second_read(public, cases))
    assess_items(full, cases, diagnostics, review)
    if not review:
        publish(REPORT, results(diagnostics), check)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--prepare-review", type=Path, help="Write a new comparison sheet instead of scoring judgments")
    args = parser.parse_args()
    run(args.directory, args.check, args.prepare_review)
