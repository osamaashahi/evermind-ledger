"""Build a blind review sheet for public V13 excerpts. No model or label data."""
import argparse
import csv
import json
from pathlib import Path
import random

LAB = Path(__file__).resolve().parent
ROOT = LAB.parents[1] / "Intelligence" / "V13"


def load(name):
    with (ROOT / (name+".csv")).open(encoding="utf8", newline="") as f:
        return list(csv.DictReader(f))


def render():
    credits = {c["id"]: c for group in ("forum", "dialog") for c in load(group+"_credits")}
    rows = [dict(id=r["id"], message=r["text"], credit=credits[r["id"]]) for r in load("public")]
    random.Random(1301).shuffle(rows)
    source = dict(rows=rows, notices=json.loads((ROOT/"dialog_notices.json").read_bytes()))
    return (LAB/"expense_review.html.in").read_text().replace(
        "__INPUT__", json.dumps(source, ensure_ascii=True).replace("<", r"\u003c"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    with args.output.open("x", encoding="utf8") as f:
        f.write(render())
