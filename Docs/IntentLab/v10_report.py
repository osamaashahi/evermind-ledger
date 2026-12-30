"""Build a self-contained results explorer from frozen V10 evaluation aggregates."""
import argparse
import json
from pathlib import Path

LAB = Path(__file__).resolve().parent
SOURCE = LAB.parents[1] / "Intelligence/Results/v10_evaluation.json"
FIELDS = ("proposal", "complete", "transaction", "item", "paid", "bill", "reason")
COUNTS = ("total", "captured", "false", "missed", "held", "wrong", "correct", "macroF1")


def measures(versions, task=None):
    """Recompute rates from counts in the browser, preserving unavailable measures."""
    rows = {}
    for model, values in versions.items():
        entry = values[task] if task else values
        row = rows[model] = {k: entry[k] for k in COUNTS if k in entry}
        for rate in ("precision", "recall"):
            if entry.get(rate) is None:
                row[rate] = None
            if task == "proposal":
                row[rate + "Wilson95"] = entry.get(rate + "Wilson95")
    return rows


def compact(report):
    tables = {}
    for section in ("groups", "aggregate", "subgroups", "development"):
        for name, versions in report[section].items():
            tables[name] = dict(section=section, total=versions["v10"]["total"],
                                intent=measures(versions), paired=report["paired"][section][name])
    for name, versions in report["layers"].items():
        row = tables[name]
        for task in ("event", "ready"):
            row[task] = measures(versions, task)
        row["controlled"] = measures(report["controlled"][name])
        row["changes"] = report["proposalChanges"][name]
    for name, versions in (report["extraction"] | report["annotatedOnly"]).items():
        row = tables[name]
        for task in FIELDS:
            if task in versions["v10"]:
                row[task] = measures(versions, task)
        row["safety"] = {model: stats["safety"] for model, stats in versions.items()}
        variants = report.get("ablations", {}).get(name)
        if variants:
            row["ablations"] = dict(measures(variants), v10=row["proposal"]["v10"])
    for model, groups in report["earlierReviews"].items():
        for name, group in groups.items():
            row = tables.setdefault(name, dict(section="review", total=group["total"]))
            for i, rater in enumerate(group["raters"], 1):
                for task in ("event", "ready"):
                    row.setdefault(f"{task}{i}", {}).update(measures({model: rater}, task))
    for model, original in report["original"].items():
        for name, stats in original["public"].items():
            key = "allPrices" if name == "all" else name
            row = tables.setdefault(key, dict(section="review", total=stats["rows"]))
            row.setdefault("prices", {})[model] = stats
        tables["regression"].setdefault("fixtures", {})[model] = original["regression"]
    for name, tasks in report["roles"].items():
        for kind, key in (("eight", "rolesEight"), ("three", "rolesThree")):
            if tasks.get(kind):
                tables[name][key] = tasks[kind]
    return tables


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new HTML file")
    parser.add_argument("--source", type=Path, default=SOURCE, help="evaluation JSON")
    args = parser.parse_args()
    data = compact(json.loads(args.source.read_bytes()))
    payload = json.dumps(data, separators=(",", ":"), allow_nan=False).replace("<", r"\u003c")
    template = (LAB / "v10_report.html.in").read_text(encoding="utf-8")
    with args.output.open("x", encoding="utf-8") as page:
        page.write(template.replace("__DATA__", payload))


if __name__ == "__main__":
    main()
