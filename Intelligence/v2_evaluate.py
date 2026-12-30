"""Paired evaluation of the frozen V1 and V2 models. Does not perform selection."""
import argparse
import json

from evaluate import evaluate
from train import ASSETS, MODEL, RESULTS, packed, publish, results
from v2_data import test_data
from v2_train import WEIGHTS


def share(n, d):
    return round(n / d, 6) if d else None


def compare(models, group, binary=False):
    measurements, predictions = {}, []
    for name, model in models.items():
        stats, rows = evaluate(model, group, binary=binary)
        stats["precision"] = share(stats["captured"], stats["captured"] + stats["false"])
        stats["recall"] = share(stats["captured"], stats["captured"] + stats["missed"])
        if not binary:
            stats["accuracy"] = share(stats["correct"], len(rows))
        measurements[name] = stats
        predictions.append(rows)

    def changes(which, matches):
        improved, lost = [], []
        for before, after in zip(*predictions, strict=True):
            if which(before) and matches(before) != matches(after):
                (improved if matches(after) else lost).append(before["id"])
        return {"corrected": improved, "regressed": lost}

    diffs = {}
    if not binary:
        diffs["label"] = changes(lambda row: True, lambda r: r["label"] == r["expected"])
    diffs["purchases"] = changes(lambda r: r["expected"] == "purchase",
                                 lambda r: r["decision"] == "purchase")
    diffs["holds"] = changes(lambda r: r["expected"] != "purchase",
                             lambda r: r["decision"] != "purchase")
    measurements["changes"] = diffs
    return measurements, predictions[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    models = {key: json.loads(path.read_text(encoding="utf-8"))
              for key, path in (("v1", MODEL), ("v2", WEIGHTS))}
    report, fixtures = {}, []
    for key, group in test_data().items():
        report[key], predictions = compare(models, group, binary=key == "regression")
        fixtures.extend(predictions)
        for name in models:
            row = report[key][name]
            print(key, name, len(group), {k: row.get(k) for k in
                  ("accuracy", "precision", "recall", "captured", "missed", "false", "abstain")})
    publish(RESULTS / "v2_evaluation.json", results(report), args.check)
    parity = "[\n" + ",\n".join(map(packed, fixtures)) + "\n]\n"
    publish(ASSETS / "IntentV2Parity.json", parity, args.check)


if __name__ == "__main__":
    main()
