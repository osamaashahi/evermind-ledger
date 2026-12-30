"""Build a standalone, offline explorer of frozen V13 aggregates."""
import argparse
import json
from pathlib import Path

if __package__:
    from .v11_report import compact
else:
    from v11_report import compact

LAB = Path(__file__).resolve().parent
SOURCE = LAB.parents[1] / "Intelligence/Results/v13_evaluation.json"


def add_diagnostics(tables, diagnostics):
    """Keep proposal risks separate from errors in fields suggested for review."""
    for name, group in diagnostics["groups"].items():
        table = tables[name]
        proposals = table["proposal"]
        if group.keys() != proposals.keys():
            raise ValueError(f"Different model coverage on {name}")
        for model, stats in group.items():
            outcomes = stats["outcomes"]
            totals = proposals[model]
            wrong = sum(n for key, n in outcomes.items() if key.startswith("wrong_"))
            false = wrong + sum(n for key, n in outcomes.items() if key.startswith("false_"))
            if (stats["total"] != totals["total"] or sum(outcomes.values()) != totals["total"]
                    or outcomes.get("exact", 0) != totals["captured"] or wrong != totals["wrong"]
                    or false != totals["false"] or outcomes.get("correctHold", 0) != totals["held"]):
                raise ValueError(f"Proposal counts changed for {model} on {name}")
            table["safety"][model] = dict(
                table["safety"][model], proposals=totals["captured"] + totals["false"],
                unsupported=stats["noPersonalAmountProposed"], groupTotal=stats["groupTotalProposed"],
                otherPayer=outcomes.get("false_other_payer", 0))
        full, gated = proposals["hybrid13"], proposals["gated13"]
        extra = diagnostics["overrides"][name]
        exact = full["captured"] - gated["captured"]
        if (extra.get("exact", 0) != exact or sum(extra.values()) != exact + full["false"] - gated["false"]):
            raise ValueError(f"Override counts changed on {name}")


def render(report, diagnostics=None):
    tables = compact(report, primary="hybrid13")
    if diagnostics is not None:
        add_diagnostics(tables, diagnostics)
    payload = json.dumps(tables, separators=(",", ":"), allow_nan=False).replace("<", r"\u003c")
    template = (LAB / "v13_report.html.in").read_text(encoding="utf-8")
    return template.replace("__DATA__", payload)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new HTML file")
    parser.add_argument("--source", type=Path, default=SOURCE, help="evaluation JSON")
    args = parser.parse_args()
    source = args.source.with_name("v13_diagnostics.json")
    diagnostics = json.loads(source.read_bytes()) if source.is_file() else None
    page = render(json.loads(args.source.read_bytes()), diagnostics)
    with args.output.open("x", encoding="utf-8") as output:
        output.write(page)
