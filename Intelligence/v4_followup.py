"""A single additional training run using the frozen V4 recipe without tuning."""
import argparse
import json

from model import scores
from train import RESULTS, packed, publish, results, routing
from v2_train import robust_fit
from v4_data import FOLLOWUP, SUPPLEMENT, additions, training_sets
from v4_train import FITS


def train():
    old, recent, pairs, dev = training_sets()
    extra = additions(SUPPLEMENT)
    protocol = json.loads((RESULTS / "v4_validation.json").read_text(encoding="utf-8"))
    name = protocol["selected"]
    context, dropout, exposure, seed = FITS[name]
    cutoff = protocol["candidates"][name]["selectedCutoff"]
    if (name, context, dropout, exposure, seed, cutoff) != ("lexical", False, 0.25, 1, 2319, 0.7):
        raise ValueError("Expected the original V4 recipe")
    new = recent + pairs + extra
    model = robust_fit(old, new, dropout=dropout, repeats=3, seed=seed)
    model["cutoff"] = cutoff
    checks = {key: routing(rows, [scores(model, r.text) for r in rows], cutoff) for key, rows in dev.items()}
    floors = protocol["floors"]
    return model, dict(training=len(old + new), added=len(extra), routing=checks, floors=floors,
                       floorsMet=all(r["captured"] >= floors[k] for k, r in checks.items()))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    model, report = train()
    print(report)
    publish(FOLLOWUP, packed(model) + "\n", args.check)
    publish(RESULTS / "v4b_validation.json", results(report), args.check)
