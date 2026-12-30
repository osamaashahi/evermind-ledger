"""Export only the previous train/development inputs for a separate experiment."""
import argparse
from dataclasses import asdict
import csv
import io
import json
from pathlib import Path
import random
import zipfile

from dataset import ROOT, Row
from v3_data import fit_inputs, records, V3


def table(rows):
    stream = io.StringIO(newline="")
    writer = csv.DictWriter(stream, fieldnames=list(rows[0]), lineterminator="\n")
    writer.writeheader()
    writer.writerows(rows)
    return stream.getvalue()


def export(path):
    old, extra, dev, public, pairs = fit_inputs()
    train = old + extra + public + pairs
    notices = json.loads((V3 / "notices.json").read_text(encoding="utf-8"))
    projects = records("train")
    credits = {row["id"]: {k: row[k] for k in ("repo", "source_url")} for row in projects}
    notices = {r["repo"]: notices[r["repo"]] for r in projects}
    # Neutral IDs and shuffled order prevent label leakage from the original
    # source prefixes, consecutive contrast pairs or ordered development rows.
    rng = random.Random(482)
    attribution = []
    with zipfile.ZipFile(path, "x", compression=zipfile.ZIP_DEFLATED) as out:
        for key, group in (("train", train), ("development", dev)):
            rng.shuffle(group)
            clean = []
            for i, row in enumerate(group, 1):
                identity = f"{key[0]}{i:05d}"
                clean.append(asdict(Row(identity, row.label, row.text)))
                if row.id in credits:
                    attribution.append(dict(id=identity, **credits[row.id]))
                elif row.id.startswith("H"):
                    attribution.append(dict(id=identity, repo="CLINC150",
                                            source_url=f"train index {int(row.id[1:])}"))
            out.writestr(key + ".csv", table(clean))
        out.writestr("CREDITS.csv", table(attribution))
        out.writestr("LICENSES.json", json.dumps(notices, sort_keys=True, ensure_ascii=False, indent=2))
        clinc = (ROOT / "V2/ATTRIBUTION.md").read_text(encoding="utf-8")
        _, source = clinc.split("selected English messages from ", 1)
        source, _ = source.split("Evermind selected and reorganized", 1)
        out.writestr("CLINC.md", "# CLINC150 attribution\n\nThis subset contains 156 selected English "
                     "messages from " + source + "Evermind shuffled the examples, replaced identifiers, "
                     "mapped labels and changed the format. Message text is unchanged. CREDITS.csv "
                     "gives zero-based training array indices. No endorsement is implied. "
                     "Retain this notice with the extracts and derived models.\n")
        out.writestr("PROMPT.md", (ROOT.parent / "Docs/IndependentIntentPrompt.md").read_bytes())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path", type=Path, help="New ZIP path")
    export(parser.parse_args().path)
