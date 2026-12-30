"""Build a standalone, offline explorer of frozen V11 aggregates."""
import argparse
import json
from pathlib import Path

if __package__:
    from .v10_report import FIELDS, measures
else:
    from v10_report import FIELDS, measures

LAB = Path(__file__).resolve().parent
SOURCE = LAB.parents[1] / "Intelligence/Results/v11_evaluation.json"
PRIMARY = "hybrid11"


def compact(report, primary=PRIMARY):
    """Keep denominators and missing values intact, without embedding messages."""
    tables = {}
    for section in ("groups", "aggregate", "subgroups", "development"):
        for name, versions in report[section].items():
            tables[name] = dict(section=section, total=versions[primary]["total"],
                                intent=measures(versions), paired=report["paired"][section][name])
    for name, versions in report["layers"].items():
        row = tables[name]
        for task in ("event", "ready"):
            row[task] = measures(versions, task)
        row["controlled"] = measures(report["controlled"][name])
        row["changes"] = report["proposalChanges"][name]
        row["funnel"] = report["funnel"][name]
        for model, stages in row["funnel"].items():
            metric = report["extraction"][name][model]["proposal"]
            if (sum(stages.values()) != 2 * stages["required"]
                    or stages["required"] != metric["required"] or stages["exact"] != metric["captured"]):
                raise ValueError(f"Inconsistent proposal counts for {name}/{model}")
    for name, versions in (report["extraction"] | report["annotatedOnly"]).items():
        row = tables[name]
        for task in FIELDS:
            if task in versions[primary]:
                row[task] = measures(versions, task)
        row["safety"] = {model: stats["safety"] for model, stats in versions.items()}
        variants = report.get("ablations", {}).get(name)
        if variants:
            row["ablations"] = {primary: row["proposal"][primary], **measures(variants)}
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
    template = (LAB / "v11_report.html.in").read_text(encoding="utf-8")
    with args.output.open("x", encoding="utf-8") as page:
        page.write(template.replace("__DATA__", payload))


if __name__ == "__main__":
    main()
