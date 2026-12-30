"""Render the offline interactive report as a self-contained HTML file."""
import argparse
from hashlib import sha256
from pathlib import Path

DOCS = Path(__file__).resolve().parent
ASSETS = DOCS.parents[1] / "EvermindTests/IntentResearch/Assets"
# The explanatory text, example IDs and chart denominators refer to this run.
FROZEN = {
    "MODEL": ("IntentModel.json", "f2653cda1949e30aa6d745617d9b0f83f6b534a7a442ac7551613f59ca7c3e61"),
    "ROWS": ("IntentParity.json", "f3c8adc65ad3640a3e94b4af88e09de2171749bfecef8a05efe5b8caef2097ad"),
}


def render(compare=False):
    template = "compare.html.in" if compare else "report.html.in"
    html = (DOCS / template).read_text(encoding="utf-8")
    for slot, name in (("STYLES", "style.css"), ("ENGINE", "classifier.js")):
        html = html.replace(f"@@{slot}@@", (DOCS / name).read_text(encoding="utf-8").rstrip("\n"))
    for slot, (name, expected) in FROZEN.items():
        source = (ASSETS / name).read_text(encoding="utf-8")
        if sha256(source.encode("utf-8")).hexdigest() != expected:
            raise ValueError(f"{name} changed. Review the report against the new data first.")
        # Keep literal tags in the JSON from closing the surrounding script.
        html = html.replace(f"@@{slot}@@", source.replace("<", r"\u003c"))
    if compare:
        for slot, name in (("NEW", "IntentV2.json"), ("CASES", "IntentV2Parity.json")):
            data = (ASSETS / name).read_text(encoding="utf-8")
            html = html.replace(f"@@{slot}@@", data.replace("<", r"\u003c"))
    return html


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new .html file")
    parser.add_argument("--compare", action="store_true", help="compare V1 and V2")
    args = parser.parse_args()
    path = args.output
    if path.suffix.lower() != ".html":
        parser.error("Choose a new .html file")
    content = render(args.compare)
    with path.open("x", encoding="utf-8", newline="\n") as out:
        out.write(content)
    print(f"Open {path} in a browser with JavaScript enabled.")
