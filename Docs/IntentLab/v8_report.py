"""Build an offline comparison from the frozen V8 evaluation aggregates."""
import argparse
import json
from pathlib import Path

LAB = Path(__file__).resolve().parent
SOURCE = LAB.parents[1] / "Intelligence/Results/v8_evaluation.json"
FIELDS = ("proposal", "complete", "transaction", "item", "paid", "bill", "reason")


def measures(versions):
    """Keep counts and availability flags. Some routing sets lack positive labels."""
    keys = ("total", "captured", "false", "missed", "held", "wrong", "correct",
            "precision", "recall", "precisionWilson95", "recallWilson95", "macroF1")
    return {v: {k: stats[k] for k in keys if k in stats} for v, stats in versions.items()}


def compact(report):
    tables = {}
    for section in ("groups", "aggregate", "subgroups", "development"):
        for name, versions in report[section].items():
            tables[name] = dict(section=section, total=versions["v8"]["total"],
                                intent=measures(versions), paired=report["paired"][section][name])
    for name, versions in report["layers"].items():
        row = tables[name]
        for task in ("event", "ready"):
            row[task] = measures({v: stats[task] for v, stats in versions.items()})
        row["controlled"] = measures(report["controlled"][name])
        row["ablations"] = measures(report["ablations"][name])
        row["changes"] = report["proposalChanges"][name]
    for name, versions in (report["extraction"] | report["annotatedOnly"]).items():
        row = tables[name]
        for task in FIELDS:
            if task in versions["v8"]:
                row[task] = measures({v: stats[task] for v, stats in versions.items()})
        row["safety"] = {v: stats["safety"] for v, stats in versions.items()}
        if "ablations" in row:
            row["ablations"]["v8"] = row["proposal"]["v8"]
    reviews = report["earlierReviews"]
    for name, group in reviews["v8"].items():
        row = tables.setdefault(name, dict(section="review", total=group["total"]))
        for i in range(len(group["raters"])):
            for task in ("event", "ready"):
                row[f"{task}{i + 1}"] = measures({
                    v: data[name]["raters"][i][task] for v, data in reviews.items()
                })
    original = report["original"]
    for name, stats in original["v8"]["public"].items():
        key = "allPrices" if name == "all" else name
        row = tables.setdefault(key, dict(section="review", total=stats["rows"]))
        row["prices"] = {v: data["public"][name] for v, data in original.items()}
    tables["regression"]["fixtures"] = {v: data["regression"] for v, data in original.items()}
    return tables


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new HTML file")
    path = parser.parse_args().output
    data = compact(json.loads(SOURCE.read_bytes()))
    payload = json.dumps(data, separators=(",", ":"), allow_nan=False).replace("<", r"\u003c")
    template = (LAB / "v8_report.html.in").read_text(encoding="utf-8")
    with path.open("x", encoding="utf-8") as page:
        page.write(template.replace("__DATA__", payload))


if __name__ == "__main__":
    main()
