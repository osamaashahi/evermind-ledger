"""Verify the independent submission's frozen predictions without executing uploaded code."""
import argparse
from collections import Counter
import csv
import hashlib
import json
import math
from pathlib import Path

from dataset import LABELS
from evaluate import evaluate_vectors
from model import decision, scores
from train import RESULTS, packed, publish, results, top
from v4_data import FOLLOWUP, audit, evaluation_sets
from v4_evaluate import PATHS, paired, partitions, rates

ARM = "independent"
CUTOFF = 0.5831
SCORES = RESULTS / "independent_scores.jsonl"
MODEL_HASH = "2ab3634bae1b608cbc387c1538e95e511c89c16aa5d43a889583bab60d33945d"
SCORE_HASH = "fd89eefef01fa26731321dbc0e69a97c770f5c4f1f1dae54b43b2ff77207cdca"


def unique_rows(sections):
    rows = [r for section in ("groups", "development") for group in sections[section].values() for r in group]
    if len({r.id for r in rows}) != len(rows):
        raise ValueError("IDs must be unique across evaluation and development")
    return rows


def validate(row, vector):
    if (not isinstance(vector, list) or len(vector) != len(LABELS)
            or any(type(p) not in (int, float) or not 0 <= p <= 1 for p in vector)
            or abs(sum(vector) - 1.0) > 1e-9):
        raise ValueError(f"Invalid scores at {row.id}")


def load_scores(rows):
    raw = SCORES.read_bytes()
    if hashlib.sha256(raw).hexdigest() != SCORE_HASH:
        raise ValueError("Changed independent score snapshot")
    vectors = {}
    for row, line in zip(rows, raw.splitlines(), strict=True):
        key, *vector = json.loads(line)
        if key != row.id:
            raise ValueError(f"Unexpected ID at {row.id}")
        validate(row, vector)
        vectors[key] = vector
    return vectors


def verify_replay(rows, vectors, stream):
    """Match all ten scores and independently check both decisions for every input."""
    for row, line in zip(rows, stream, strict=True):
        emitted = json.loads(line)
        vector = emitted["scores"]
        validate(row, vector)
        if (vectors[row.id] != vector or top(vector) != emitted["label"]
                or decision(vector, CUTOFF) != emitted["decision"]):
            raise ValueError(f"Prediction differs at {row.id}")


def score_all(rows, submission):
    all_scores, thresholds = {}, {}
    for name, path in (PATHS | {"v4b": FOLLOWUP}).items():
        model = json.loads(path.read_text(encoding="utf-8"))
        if model["labels"] != list(LABELS):
            raise ValueError(f"Incompatible label order for {name}")
        all_scores[name] = {r.id: scores(model, r.text) for r in rows}
        thresholds[name] = model["cutoff"]
    all_scores[ARM], thresholds[ARM] = submission, CUTOFF
    return all_scores, thresholds


def compare(sections, vectors, thresholds):
    original = json.loads((RESULTS / "v4b_evaluation.json").read_text(encoding="utf-8"))
    output = dict(modelSha256=MODEL_HASH, scoresSha256=SCORE_HASH, labels=LABELS, paired={})
    for section, groups in sections.items():
        output[section], output["paired"][section] = {}, {}
        for name, rows in groups.items():
            binary = name in {"regression", "oldFixed"} or len({r.label for r in rows}) == 1
            runs, predictions = {}, {}
            for arm, data in vectors.items():
                v = [data[row.id] for row in rows]
                stats, preds = evaluate_vectors(rows, v, thresholds[arm], binary)
                rates(stats)
                if arm != ARM and stats != original[section][name][arm]:
                    raise ValueError(f"Historical comparison changed for {arm}/{name}")
                if not binary and {r.label for r in rows} == set(LABELS):
                    loss = sum(-math.log(max(p[LABELS.index(r.label)], 1e-15))
                               for r, p in zip(rows, v, strict=True))
                    stats["logLoss"] = round(loss / len(rows), 6)
                stats["falseByLabel"] = dict(Counter(p["expected"] for p in preds
                                                      if p["expected"] != "purchase" and p["decision"] == "purchase"))
                runs[arm], predictions[arm] = stats, preds
            output[section][name] = runs
            output["paired"][section][name] = {k: paired(p, predictions[ARM])
                                                for k, p in predictions.items() if k != ARM}
    return output


def review(path, groups, vectors, thresholds):
    with path.open("x", encoding="utf-8", newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow(["group", "id", "expected"] + [
            f"{arm}_{key}" for arm in vectors for key in ("top", "decision", "purchase_score")])
        for name, rows in groups.items():
            for r in rows:
                fields = [name, r.id, r.label]
                for arm, data in vectors.items():
                    v = data[r.id]
                    fields.extend([top(v), decision(v, thresholds[arm]), round(v[0], 12)])
                writer.writerow(fields)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--review", type=Path, help="new six-model CSV excluding development")
    parser.add_argument("--inputs", type=Path, help="export text-only JSONL for a separate offline replay")
    parser.add_argument("--replay", type=Path, help="check one JSONL output per input in order")
    args = parser.parse_args()
    audit(followup=True)
    sections = partitions(evaluation_sets(followup=True))
    rows = unique_rows(sections)
    frozen = load_scores(rows)
    if args.inputs:
        with args.inputs.open("x", encoding="utf-8", newline="\n") as stream:
            stream.writelines(packed({"text": r.text}) + "\n" for r in rows)
    if args.replay:
        with args.replay.open(encoding="utf-8") as stream:
            verify_replay(rows, frozen, stream)
        print(f"Verified all {len(rows)} predictions")
    vectors, thresholds = score_all(rows, frozen)
    report = compare(sections, vectors, thresholds)
    publish(RESULTS / "independent_evaluation.json", results(report), args.check)
    if args.review:
        review(args.review, sections["groups"], vectors, thresholds)
    print("Purchases / false referrals", *vectors)
    for section in sections:
        for name, runs in report[section].items():
            print(name, *(f"{r['captured']}/{r['false']}" for r in runs.values()))


if __name__ == "__main__":
    main()
