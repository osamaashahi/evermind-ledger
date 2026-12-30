"""Evaluate the frozen candidate. This script never fits or adjusts weights."""
import argparse
from collections import Counter
import json

from dataset import LABELS, audit, regression
from model import scores, decision
from train import ASSETS, MODEL, RESULTS, classification, packed, publish, results, routing, top


def evaluate(model, rows, binary=False):
    vectors = [scores(model, r.text) for r in rows]
    return evaluate_vectors(rows, vectors, model["cutoff"], binary)


def evaluate_vectors(rows, vectors, cutoff, binary=False):
    """Apply the same routing and metrics to in-house and independent scores."""
    decisions = [decision(vector, cutoff) for vector in vectors]
    metrics = routing(rows, vectors, cutoff)
    metrics["abstain"] = decisions.count("abstain")
    if not binary:
        metrics.update(classification(rows, vectors))
        metrics["decisionsByLabel"] = {
            label: dict(Counter(d for r, d in zip(rows, decisions) if r.label == label))
            for label in LABELS
        }
    fixtures = [dict(id=r.id, text=r.text, expected=r.label, label=top(v), decision=d,
                     scores=[round(p, 12) for p in v])
                for r, v, d in zip(rows, vectors, decisions, strict=True)]
    return metrics, fixtures


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="compare results without overwriting")
    args = parser.parse_args()
    model = json.loads(MODEL.read_text(encoding="utf-8"))
    _, _, partitions = audit()
    summary, fixtures = {}, []
    for name, group in partitions.items():
        stats, rows = evaluate(model, group)
        if name == "pairs":
            correct = [(r["decision"] == "purchase") == (r["expected"] == "purchase") for r in rows]
            stats["pairsBothRoutedCorrectly"] = sum(a and b for a, b in zip(correct[::2], correct[1::2]))
            for field, metric in (("label", "pairsBothTopLabelsCorrect"),
                                  ("decision", "pairsBothDecisionsExact")):
                exact = [r[field] == r["expected"] for r in rows]
                stats[metric] = sum(a and b for a, b in zip(exact[::2], exact[1::2]))
        summary[name] = stats
        fixtures.extend(rows)
    combined = sum(partitions.values(), [])
    summary["combined"], _ = evaluate(model, combined)
    # Sensitivity analysis only. The Swift test fixture uses the cutoff
    # selected in train.py, without access to any of these results.
    vectors = [scores(model, r.text) for r in combined]
    summary["combined"]["sensitivity"] = [routing(combined, vectors, t)
                                            for t in (0.5, 0.55, 0.7, 0.8, 0.9, 0.95, 0.99)]
    summary["regression"], reg = evaluate(model, regression(), binary=True)
    for name, stats in summary.items():
        print(name, {k: v for k, v in stats.items() if not isinstance(v, (dict, list))})
    publish(RESULTS / "evaluation.json", results(summary), args.check)
    # Every Swift fixture is also a readable record of the individual prediction.
    content = "[\n" + ",\n".join(map(packed, fixtures + reg)) + "\n]\n"
    publish(ASSETS / "IntentParity.json", content, args.check)


if __name__ == "__main__":
    main()
