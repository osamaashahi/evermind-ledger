"""Score separate offline judgments without replacing or updating the frozen test."""
import argparse
import json
from pathlib import Path

from v7_data import NUM
from v7_metrics import metric
from v9_data import read_csv
from v13_data import load
from v13_diagnose import proposal
from v13_evaluate import NATIVE


def judgments(export, rows):
    if export["version"] != 13 or export["offsets"] != "Unicode code points, end exclusive":
        raise ValueError("Unexpected review format")
    answers = {}
    for entry in export["answers"]:
        key = entry["id"]
        if key not in rows or key in answers:
            raise ValueError("Missing or repeated ID")
        text = rows[key].text
        choice = entry["choice"]
        if choice in ("unsure", "hold"):
            answers[key] = "unsure" if choice == "unsure" else None
        elif choice == "purchase":
            for field in ("item", "paid"):
                a, b = entry[field]
                if (type(a) is not int or type(b) is not int or not 0 <= a < b <= len(text)
                        or not text[a:b].strip()):
                    raise ValueError(f"Invalid {field} range for {key}")
            i, j = entry["item"]
            p, q = entry["paid"]
            if [m.span() for m in NUM.finditer(text)] != [(p, q)] or (i < q and p < j):
                raise ValueError(f"Invalid item or payment for {key}")
            answers[key] = dict(item=text[i:j], paid=text[p:q], bill="")
        else:
            raise ValueError(f"Unknown decision on {key}")
    if answers.keys() != rows.keys():
        raise ValueError("Incomplete review")
    return answers


def compare(readings, rows, cases):
    # An unsure answer never becomes a negative. Require exact agreement
    # on all answers if multiple reviewers are supplied.
    selected = {k: readings[0][k] for k in rows
                if readings[0][k] != "unsure" and all(v[k] == readings[0][k] for v in readings)}
    if not selected:
        raise ValueError("No agreed judgments to score")
    return dict(readers=len(readings), total=len(rows), agreed=len(selected),
                unresolved=sorted(rows.keys()-selected.keys()),
                proposals={arm: metric((truth, proposal(rows[k], cases[k], arm))
                                       for k, truth in selected.items()) for arm in NATIVE})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cases", type=Path)
    parser.add_argument("reviews", type=Path, nargs="+")
    args = parser.parse_args()
    rows = {r.id: r for r in load("public")}
    cases = {c["id"]: c for c in read_csv(args.cases) if c["dataset"] == "public13"}
    if cases.keys() != rows.keys():
        raise ValueError("Expected the V13 case export")
    reviews = [judgments(json.loads(f.read_bytes()), rows) for f in args.reviews]
    print(json.dumps(compare(reviews, rows, cases), indent=2))
