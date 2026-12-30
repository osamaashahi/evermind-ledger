"""Aggregate-only scoring for a private, adjudicated human test cohort."""
import argparse
import csv
from datetime import date
import json
from pathlib import Path
import sys

# Execute the scorer from the public checkout. The study folder stays separate.
ROOT = Path(__file__).resolve().parents[2]
if not (ROOT / "Intelligence/v2_data.py").is_file():
    raise SystemExit("Run Docs/Study/score.py from the Evermind source checkout.")
sys.path.insert(0, str(ROOT / "Intelligence"))
from dataset import LABELS, Row, canonical
from model import tokens
from train import MODEL
from v2_data import fit_data
from v2_evaluate import compare
from v2_train import WEIGHTS


def read(path, key):
    indexed = {}
    with path.open(encoding="utf-8-sig", newline="") as stream:
        for row in csv.DictReader(stream):
            if None in row or None in row.values() or not row[key] or row[key] in indexed:
                raise ValueError(f"Check fields and IDs in {path.name}")
            indexed[row[key]] = row
    return indexed


def cohort(folder, today):
    if folder.resolve().is_relative_to(ROOT):
        raise ValueError("Use a separate private study folder outside the repository")
    writers = read(folder / "private/Permissions.csv", "writer_code")
    responses = read(folder / "private/Responses.csv", "message_id")
    labels = read(folder / "review/Final.csv", "message_id")
    keys = read(ROOT / "Docs/Study/private/Key.csv", "card_id")
    if not responses or responses.keys() != labels.keys():
        raise ValueError("Provide matching nonempty response and final review files")

    rows, used, cards = [], set(), set()
    for mid, response in responses.items():
        writer, card = response["writer_code"], response["card_id"]
        record, label = writers[writer], labels[mid]
        if not (record["status"] == "active" and record["split"] == "test"
                and record["permission"] in {"TEST", "TRAIN"} and record["form_version"].strip()
                and record["deck"] == keys[card]["deck"] and (writer, card) not in cards):
            raise ValueError("Check permission, split, status and card assignments")
        consent, deadline, deletion = (date.fromisoformat(record[k])
                                       for k in ("consent_date", "withdraw_by", "delete_by"))
        if not consent <= deadline < today < deletion:
            raise ValueError("Check collection, withdrawal and deletion dates")
        if (not label["reviewer_code"].strip() or label["intent"] not in LABELS
                or not response["actual_wording"].strip()
                or response["actual_wording"] != label["actual_wording"]):
            raise ValueError("Check text alignment and final reviews")
        rows.append(Row(mid, label["intent"], label["actual_wording"]))
        used.add(writer)
        cards.add((writer, card))
    return rows, len(used)


def aggregate(rows, authors):
    # Retain naturally recurring responses from different people. Report exact
    # exposure to previously seen wording separately instead of hiding easy cases.
    known = sum(fit_data(), [])
    strings = {canonical(r.text) for r in known}
    shapes = {tuple(tokens(r.text)) for r in known}
    novel = [r for r in rows if canonical(r.text) not in strings and tuple(tokens(r.text)) not in shapes]
    models = {"v1": json.loads(MODEL.read_text()), "v2": json.loads(WEIGHTS.read_text())}
    output = {"writers": authors, "messages": len(rows), "overlap": len(rows) - len(novel)}
    for name, group in (("all", rows), ("unseen", novel)):
        if not group:
            continue
        stats, _ = compare(models, group)
        fields = ("total", "correct", "accuracy", "captured", "missed", "false", "held",
                  "precision", "recall", "abstain")
        output[name] = {v: {k: stats[v][k] for k in fields} for v in models}
    return output


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("private_study", type=Path)
    args = parser.parse_args()
    try:
        report = aggregate(*cohort(args.private_study, date.today()))
    except (KeyError, ValueError, csv.Error, OSError):
        raise SystemExit("Study validation failed. Check your private test-only files against the guide.")
    print(json.dumps(report, indent=2))
