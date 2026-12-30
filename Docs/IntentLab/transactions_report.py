"""Build the standalone transaction results explorer from the frozen V7 report."""
import argparse
import json
from pathlib import Path

LAB = Path(__file__).resolve().parent
SOURCE = LAB.parents[1] / "Intelligence/Results/v7_evaluation.json"
FIELDS = ("proposal", "transaction", "complete", "item", "paid", "bill", "reason")


def measures(rows):
    """Preserve missing benchmark rates even where counts alone suggest a value."""
    keys = ("total", "captured", "false", "missed", "held", "wrong", "correct", "precision", "recall")
    return {name: [stats.get(k) for k in keys] for name, stats in rows.items()}


def compact(report):
    tables = {}
    for section in ("groups", "aggregate", "subgroups", "development"):
        for name, versions in report[section].items():
            tables[name] = dict(section=section, intent=measures(versions))
    for name, versions in report["layers"].items():
        for task in ("event", "ready"):
            tables[name][task] = measures({v: row[task] for v, row in versions.items()})
        tables[name]["controlled"] = measures(report["controlled"][name])
    reviews = report["earlierReviews"]
    for name in reviews["v7"]:
        target = tables.setdefault(name, dict(section="review"))
        for i in range(2):
            for task in ("event", "ready"):
                target[task + str(i + 1)] = measures({
                    v: groups[name]["raters"][i][task] for v, groups in reviews.items()
                })
    for name, stats in (report["extraction"] | report["annotatedOnly"]).items():
        tables[name]["native"] = measures({k: stats[k] for k in FIELDS if k in stats})
        tables[name]["safety"] = stats["safety"]
    return dict(tables=tables, original=report["original"])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new HTML file")
    path = parser.parse_args().output
    data = compact(json.loads(SOURCE.read_bytes()))
    payload = json.dumps(data, separators=(",", ":"), allow_nan=False).replace("<", r"\u003c")
    template = (LAB / "transactions_report.html.in").read_text(encoding="utf-8")
    with path.open("x", encoding="utf-8") as f:
        f.write(template.replace("__DATA__", payload))


if __name__ == "__main__":
    main()
