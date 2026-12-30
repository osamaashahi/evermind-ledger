"""Fit and select on training and development data only."""
import argparse
from collections import Counter
import json

from dataset import LABELS, ROOT, check_disjoint, read, training
from model import DESIGNS, decision, fit, scores, tokens

ASSETS = ROOT.parent / "EvermindTests/IntentResearch/Assets"
RESULTS = ROOT / "Results"
MODEL = ASSETS / "IntentModel.json"
CUTOFFS = (0.50, 0.55, 0.60, 0.65, 0.70, 0.75, 0.80, 0.85,
           0.90, 0.95, 0.98, 0.99, 0.995, 0.999, 1.0)


def publish(path, content, check):
    if check:
        if path.read_bytes() != content.encode("utf-8"):
            raise ValueError(f"Outdated {path.name}. Rebuild the experiment and review changes.")
    else:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8", newline="\n")


def packed(value):
    return json.dumps(value, ensure_ascii=False, allow_nan=False,
                      sort_keys=True, separators=(",", ":"))


def results(value):
    return json.dumps(value, indent=2, allow_nan=False, sort_keys=True) + "\n"


def top(vector):
    return LABELS[vector.index(max(vector))]


def routing(rows, vectors, cutoff):
    counts = Counter((r.label == "purchase", decision(v, cutoff) == "purchase")
                     for r, v in zip(rows, vectors, strict=True))
    return dict(cutoff=cutoff, captured=counts[True, True], missed=counts[True, False],
                false=counts[False, True], held=counts[False, False])


def classification(rows, vectors):
    predicted = [top(v) for v in vectors]
    matrix = Counter((r.label, p) for r, p in zip(rows, predicted, strict=True))
    true = Counter(r.label for r in rows)
    called = Counter(predicted)
    f1 = {label: 2 * matrix[label, label] / max(1, true[label] + called[label]) for label in LABELS}
    return dict(correct=sum(matrix[k, k] for k in LABELS), total=len(rows),
                macroF1=round(sum(f1.values()) / len(LABELS), 6),
                f1={k: round(v, 6) for k, v in f1.items()})


def select(train, validation):
    check_disjoint(train, validation)
    if {tokens_key(r.text) for r in train} & {tokens_key(r.text) for r in validation}:
        raise ValueError("Normalized overlap between training and validation")
    best, rank, trials = None, None, {}
    for design in DESIGNS:
        model = fit(train, design)
        vectors = [scores(model, r.text) for r in validation]
        stats = classification(validation, vectors)
        sweep = [routing(validation, vectors, t) for t in CUTOFFS]
        # Within a tie, prefer the lowest cutoff achieving that operating point.
        choice = min(sweep, key=lambda c: (c["false"], -c["captured"], c["cutoff"]))
        trials[design] = dict(classification=stats, selection=choice, sweep=sweep)
        model["cutoff"] = choice["cutoff"]
        key = (-choice["false"], choice["captured"], stats["macroF1"], -len(model["weights"]))
        if rank is None or key > rank:
            rank, best = key, model
    return best, trials


def tokens_key(text):
    return tuple(tokens(text))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="check reproducibility without writing")
    args = parser.parse_args()
    train, validation = training(), read("validation")
    model, trials = select(train, validation)
    summary = dict(training=len(train), distinctInputs=len({tokens_key(r.text) for r in train}),
                   validation=len(validation), candidates=trials, selected=model["design"])
    for name, trial in trials.items():
        stats = trial["classification"]
        print(name, stats["correct"], "/", stats["total"], "macro F1", stats["macroF1"], trial["selection"])
    print("Selected", model["design"], "with", len(model["weights"]), "features")
    publish(MODEL, packed(model) + "\n", args.check)
    publish(RESULTS / "validation.json", results(summary), args.check)


if __name__ == "__main__":
    main()
