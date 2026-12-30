"""Build a standalone, offline explorer of frozen V12 aggregates."""
import argparse
import json
from pathlib import Path

if __package__:
    from .v11_report import compact
else:
    from v11_report import compact

LAB = Path(__file__).resolve().parent
SOURCE = LAB.parents[1] / "Intelligence/Results/v12_evaluation.json"


def render(report):
    tables = compact(report, primary="hybrid12")
    payload = json.dumps(tables, separators=(",", ":"), allow_nan=False).replace("<", r"\u003c")
    template = (LAB / "v12_report.html.in").read_text(encoding="utf-8")
    return template.replace("__DATA__", payload)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new HTML file")
    parser.add_argument("--source", type=Path, default=SOURCE, help="evaluation JSON")
    args = parser.parse_args()
    page = render(json.loads(args.source.read_bytes()))
    with args.output.open("x", encoding="utf-8") as output:
        output.write(page)
