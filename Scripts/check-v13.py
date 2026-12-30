"""Check the offline app bundle against frozen Python V13 decisions and scalar offsets.

python3 -BS Scripts/check-v13.py
python3 -BS Scripts/check-v13.py --reference
python3 -BS Scripts/check-v13.py --cases results-v13/cases.csv

Use Intelligence/v13_evaluate.py --check --export results-v13 to recreate the CSV.
Combine --reference and --cases to verify all scores with the original CPU networks.
This verifies identical predictions, including mistakes. It does not measure accuracy.
"""
import argparse
import csv
import json
from pathlib import Path
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "Intelligence"))
import v13_evaluate as reference

# Selected real hybrid13 outputs. Columns are intent decision, event flag,
# readiness score, then item and paid offsets for ready predictions only.
# Cases include mistaken proposals to guard against accidentally moving
# app-level policy into the model. M003 and B209 include non-BMP characters.
SAMPLE = {
    "R001": ("purchase", 1, 0.9863390852363, "13:19", "7:8"),
    "R003": ("quote", 0, 0.0002656500208134, "", ""),
    "R004": ("question", 0, 0, "", ""),
    "R005": ("purchase", 1, 0.8461865900259, "13:20", "25:27"),
    "R006": ("purchase", 1, 0, "", ""),
    "R009": ("abstain", 0, 0.2167857418626, "", ""),
    "R012": ("purchase", 1, 0.9820237670398, "0:4", "5:9"),
    "R018": ("purchase", 1, 0, "", ""),
    "R038": ("purchase", 1, 0.9885753963905, "7:16", "21:25"),
    "R050": ("purchase", 1, 0, "", ""),
    "R056": ("purchase", 1, 0.7320451606484, "13:17", "5:8"),
    "R061": ("purchase", 1, 0.973312926572, "6:14", "19:20"),
    "R064": ("purchase", 1, 0.6055575527341, "5:9", "19:21"),
    "R065": ("purchase", 1, 0.9664286129248, "21:26", "11:15"),
    "R070": ("purchase", 1, 0.9620859979726, "8:20", "25:27"),
    "R071": ("purchase", 1, 0.977326867977, "10:17", "22:24"),
    "R110": ("correction", 0, 0.002262729167724, "", ""),
    "R112": ("refund", 0, 0.001521040148832, "", ""),
    "R119": ("purchase", 1, 0.9802173363059, "7:21", "26:27"),
    "R133": ("purchase", 1, 0, "", ""),
    "R144": ("other_payer", 0, 0.0008946392241065, "", ""),
    "B209": ("purchase", 1, 0.9426502125489, "0:4", "6:10"),
    "M003": ("purchase", 1, 0.4488888716207, "2:16", "17:18"),
}


def offset(value):
    if not value:
        return None
    start, end = value.split(":")
    return dict(start=int(start), end=int(end))


def sample():
    return {key: dict(intent=intent, event=bool(event), readyScore=score, ready=bool(item),
                      item=offset(item), paid=offset(paid))
            for key, (intent, event, score, item, paid) in SAMPLE.items()}


def verify_reference(rows, channels, expected):
    """Verify decisions with the CPU networks and fill scores omitted from the CSV."""
    vectors, cutoffs, layers, *_ = reference.predict([rows[key] for key in expected], *channels)
    model = "hybrid13"
    for key, old in expected.items():
        output = layers[model][key]
        decision = reference.decision(vectors[model][key], cutoffs[model])
        score = old.setdefault("readyScore", output["readyScore"])
        if (decision != old["intent"] or output["ready"] != old["ready"]
                or output["event"] != old["event"] or abs(output["readyScore"] - score) > 2e-6):
            raise ValueError(f"Frozen V13 reference changed at {key}")
        for field in ("item", "paid"):
            span = output["spans"][field]
            actual = dict(start=span["start"], end=span["end"]) if output["ready"] else None
            if actual != old[field]:
                raise ValueError(f"Frozen V13 {field} changed at {key}")


def from_csv(path, rows):
    # Join by ID to get the original message, avoiding formula escaping and
    # ambiguity when an identical substring occurs more than once.
    expected = {}
    with path.open(encoding="utf-8", newline="") as file:
        for entry in csv.DictReader(file):
            key = entry["id"]
            if key in expected or key not in rows:
                raise ValueError(f"Unexpected or duplicate ID {key}")
            ready = bool(int(entry["hybrid13_ready"]))
            expected[key] = dict(intent=entry["hybrid13_decision"], ready=ready,
                                 event=bool(int(entry["hybrid13_event"])),
                                 item=offset(entry["item_hybrid13_offsets"]) if ready else None,
                                 paid=offset(entry["paid_hybrid13_offsets"]) if ready else None)
    if expected.keys() != rows.keys():
        raise ValueError("Incomplete V13 reference export")
    return expected


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--reference", action="store_true", help="Recheck selected messages with Python and C++17")
    parser.add_argument("--cases", type=Path, help="Check every decision in the V13 export")
    args = parser.parse_args()
    sections, *channels = reference.datasets(None, True)
    rows = {row.id: row for row in reference.unique_rows(sections)}
    expected = sample()
    if args.cases:
        complete = from_csv(args.cases, rows)
        for key, small in expected.items():
            if not complete[key].items() <= small.items():
                raise ValueError(f"V13 export disagrees with the frozen sample at {key}")
            complete[key] = small
        expected = complete
    if args.reference:
        verify_reference(rows, channels, expected)
    inputs = [(key, rows[key].text, result) for key, result in expected.items()]
    subprocess.run(["node", ROOT / "Scripts/check-v13.js"], input=json.dumps(inputs).encode(), check=True)


if __name__ == "__main__":
    main()
