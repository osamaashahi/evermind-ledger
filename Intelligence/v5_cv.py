"""Score grouped holdouts at preselected cutoffs. Never select on pooled holdout labels."""
import argparse
from hashlib import sha256
import json
from pathlib import Path

from evaluate import evaluate_vectors
from independent_evaluate import validate
from train import RESULTS, packed, publish, results
from v4_evaluate import paired, rates
from v5_data import specialist_pairs
from v5_folds import N_FOLDS, audit, folds, training_rows
from v5_specialist import fit, predict
from v5_train import RECIPE, combine


def train_specialists(rows, assignment, folder, expanded):
    extra = specialist_pairs(expanded)
    name = "expanded" if expanded else "specialist"
    folder.mkdir(exist_ok=True, parents=True)
    for f in range(N_FOLDS):
        base = [r for r, i in zip(rows, assignment, strict=True) if i != f]
        test = [r for r, i in zip(rows, assignment, strict=True) if i == f]
        model = fit(base, extra)
        path = folder / f"{name}-{f}.jsonl"
        with path.open("w", encoding="utf-8", newline="\n") as stream:
            for r in test:
                v = [round(x, 12) for x in predict(model, r.text)]
                stream.write(packed([r.id, *v]) + "\n")
        print("Specialist fold", f, "predictions", len(test), flush=True)


def load(folder, arm, rows, assignment):
    vectors, files = {}, {}
    for f in range(N_FOLDS):
        test = [r for r, i in zip(rows, assignment, strict=True) if i == f]
        path = folder / f"{arm}-{f}.jsonl"
        raw = path.read_bytes()
        files[path.name] = sha256(raw).hexdigest()
        for r, line in zip(test, raw.splitlines(), strict=True):
            rid, *v = json.loads(line)
            if rid != r.id or rid in vectors:
                raise ValueError(f"Holdout ID mismatch in {path.name}")
            if arm in ("specialist", "expanded"):
                if len(v) != 5:
                    raise ValueError("Expected five conditional scores")
                validate(r, v + [0]*5)
            else:
                validate(r, v)
            vectors[r.id] = v
    return vectors, files


def report(rows, assignment, folder):
    recipe = json.loads(RECIPE.read_bytes())
    output = dict(split=audit(rows, assignment), hashes={}, measures={}, paired={})
    vectors = {}
    for arm in ("lexical", "independent", "specialist", "expanded"):
        vectors[arm], files = load(folder, arm, rows, assignment)
        output["hashes"].update(files)
    vectors["v5"] = {r.id: combine(vectors["lexical"][r.id], vectors["independent"][r.id],
                                    vectors["specialist"][r.id], vectors["expanded"][r.id], recipe) for r in rows}
    for fold in [*range(N_FOLDS), "pooled"]:
        name = str(fold)
        group = [r for r, i in zip(rows, assignment, strict=True) if fold in ("pooled", i)]
        table = output["measures"][name] = {}
        predictions = {}
        for arm, threshold in (("lexical", .7), ("independent", .5831), ("v5", recipe["cutoff"])):
            v = [vectors[arm][r.id] for r in group]
            metrics, predictions[arm] = evaluate_vectors(group, v, threshold)
            table[arm] = rates(metrics)
        output["paired"][name] = {k: paired(predictions["lexical"], predictions[k])
                                   for k in ("independent", "v5")}
    return output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--train-specialists", action="store_true")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--expanded", action="store_true")
    args = parser.parse_args()
    rows = training_rows()
    assignment = folds(rows)
    audit(rows, assignment)
    if args.train_specialists:
        train_specialists(rows, assignment, args.folder, args.expanded)
        return
    data = report(rows, assignment, args.folder)
    publish(RESULTS / "v5_cv.json", results(data), args.check)
    for arm, metrics in data["measures"]["pooled"].items():
        print(arm, {k: metrics[k] for k in ("captured", "false", "precision", "recall", "accuracy")})


if __name__ == "__main__":
    main()
