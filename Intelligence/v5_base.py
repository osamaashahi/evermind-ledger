"""Reproduce the two V5 base classifiers on the same rows, with optional grouped folds."""
import argparse
import csv
from hashlib import sha256
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

from dataset import LABELS, ROOT
from independent_evaluate import validate
from model import decision, scores
from train import packed, publish, top
from v2_train import robust_fit
from v4_data import FOLLOWUP
from v5_folds import N_FOLDS, audit, folds, training_rows

V5 = ROOT / "V5"
CONTROL = V5 / "retrained.json"
# Only the two reviewed programs from the independent submission may be run.
HASHES = {
    "train.py": "500aa0a1172c15fb36673a47b79e29426907352b3f4927fd5a3e38a9ba664c28",
    "predict.py": "a2ba0dd721bf06c2527e079558564edbf50c4a1d5c182406f63e9ce6ba1e8750",
}


def reviewed(source, name, folder):
    raw = (source / name).read_bytes()
    if sha256(raw).hexdigest() != HASHES[name]:
        raise ValueError(f"Expected the reviewed independent {name}")
    target = folder / name
    target.write_bytes(raw)
    return target


def predict(source, weights, rows):
    with TemporaryDirectory() as tmp:
        work = Path(tmp)
        script = reviewed(source, "predict.py", work)
        raw = "".join(packed({"text": r.text}) + "\n" for r in rows)
        output = subprocess.run([sys.executable, "-IBS", script, "--model", weights.resolve()],
                                cwd=tmp, input=raw, capture_output=True, text=True, check=True)
        cutoff = json.loads(weights.read_bytes())["purchase_threshold"]
        vectors = []
        for row, line in zip(rows, output.stdout.splitlines(), strict=True):
            result = json.loads(line)
            v = result["scores"]
            validate(row, v)
            if result["label"] != top(v) or result["decision"] != decision(v, cutoff):
                raise ValueError(f"Inconsistent prediction {row.id}")
            vectors.append(v)
        return vectors


def train_independent(source, rows, work, workers):
    script = reviewed(source, "train.py", work)
    with (work / "train.csv").open("w", newline="", encoding="utf-8") as stream:
        writer = csv.writer(stream)
        writer.writerow(["id", "label", "text"])
        writer.writerows((r.id, r.label, r.text) for r in rows)
    subprocess.run([sys.executable, "-IBS", script, "--train", "train.csv", "--fixed-threshold",
                    "0.5831", "--out", ".", "--workers", str(workers)], cwd=work, check=True)
    return work / "model_weights.json"


def train_lexical(rows):
    family = [r for r in rows if "-" in r.id]
    extra = [r for r in rows if "-" not in r.id]
    return dict(robust_fit(family, extra, dropout=0.25, repeats=3, seed=2319), cutoff=0.70)


def run(args):
    rows = training_rows()
    assignment = folds(rows)
    audit(rows, assignment)
    for fold in range(N_FOLDS) if args.cv else [None]:
        fit = [r for r, f in zip(rows, assignment, strict=True) if f != fold]
        test = [r for r, f in zip(rows, assignment, strict=True) if f == fold]
        print(args.arm, "fold", fold, "train", len(fit), "predict", len(test), flush=True)
        with TemporaryDirectory() as tmp:
            if args.arm == "lexical":
                model = train_lexical(fit)
                if not args.cv:
                    publish(FOLLOWUP, packed(model) + "\n", True)
                    return
                vectors = [[round(p, 12) for p in scores(model, r.text)] for r in test]
            else:
                weights = train_independent(args.source, fit, Path(tmp), args.workers)
                if not args.cv:
                    publish(CONTROL, weights.read_text(encoding="utf-8"), args.check)
                    return
                vectors = predict(args.source, weights, test)
            args.output.mkdir(exist_ok=True, parents=True)
            path = args.output / f"{args.arm}-{fold}.jsonl"
            content = "".join(packed([r.id, *v]) + "\n" for r, v in zip(test, vectors, strict=True))
            publish(path, content, args.check)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arm", choices=["lexical", "independent"])
    parser.add_argument("--source", type=Path, help="directory containing the reviewed training and scoring files")
    parser.add_argument("--cv", action="store_true")
    parser.add_argument("--output", type=Path, help="directory for fold predictions")
    parser.add_argument("--workers", type=int, default=3, choices=(1, 2, 3))
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.cv and not args.output:
        parser.error("Use --output for fold predictions")
    if args.arm == "independent" and not args.source:
        parser.error("Provide the extracted independent submission with --source")
    run(args)
