"""V4 fits and threshold selection. Only training and development data are loaded."""
import argparse
from concurrent.futures import ProcessPoolExecutor
from functools import partial
import json
import math

from context_features import vocabulary
from dataset import LABELS
from model import tokens, scores
from train import classification, packed, publish, RESULTS, results, routing
from v2_train import robust_fit
from v4_data import MODEL, V3, training_sets

# Each row specifies feature set, dropout, new-pair exposure and shuffle seed.
FITS = {
    "lexical": (False, 0.25, 1, 2319),
    "context": (True, 0.25, 1, 2319),
    "repeated": (True, 0.10, 2, 4907),
    "regularized": (True, 0.35, 1, 6133),
}
RANKED = {"ranking": (False, 0.25, 1, 2319),
          "rankingLight": (False, 0.10, 1, 4907),
          "rankingRegularized": (False, 0.35, 1, 6133)}
BLENDS = {
    "contexts": ("context", "repeated", "regularized"),
    "mean": tuple(FITS),
    "rankedAverage": tuple(RANKED),
    "lexicalAverage": ("lexical", "rankedAverage"),
    "anchored": ("mean", "mean", "v3"),
}
CUTOFFS = [v / 1000 for v in range(350, 951, 25)]


def rank_step(delta, rival, weights, rng, dropout, epoch):
    # Logistic ranking loss on (purchase logit - rival logit) in the positive
    # message relative to its partner. Biases and shared features cancel.
    active = [(i, x) for i, x in delta if rng.random() >= dropout]
    margin = sum(x * (weights[i][0] - weights[i][rival]) for i, x in active)
    rate = 0.24 / math.sqrt(epoch + 1) * min(1, 24 / (1 + sum(x*x for _, x in active)))
    step = rate / (1 + math.exp(min(700, margin)))
    for i, x in active:
        weights[i][0] += step * x
        weights[i][rival] -= step * x


def contrasts(rows, examples):
    # V3 and V4 training pairs have matching P/N IDs. Use ID only to
    # align examples, never as a model input or for a prediction.
    updates = []
    for i, row in enumerate(rows):
        if not row.id.endswith("P"):
            continue
        if rows[i+1].id != row.id[:-1] + "N":
            raise ValueError(f"Unmatched training example {row.id}")
        positive, target = examples[i]
        negative, rival = examples[i+1]
        if target != 0 or rival == 0:
            raise ValueError(f"Invalid contrast at {row.id}")
        values = dict(positive)
        for k, v in negative:
            values[k] = values.get(k, 0) - v
        delta = [(k, x) for k, x in sorted(values.items()) if x]
        updates.append(partial(rank_step, delta, rival))
    return updates


def average(models):
    """Fuse linear models before softmax, preserving a single sparse prediction."""
    base = dict(models[0])
    common = next((m["common"] for m in models if m.get("common")), None)
    for m in models:
        if (m["labels"] != list(LABELS) or m["features"] != "mixed"
                or m.get("common", common) != common):
            raise ValueError("Incompatible feature maps")
    if common:
        base.update(common=common, version=2)
    zero = [0.0] * len(LABELS)

    def combine(vectors):
        return [round(sum(column) / len(models), 8) for column in zip(*vectors, strict=True)]

    base["bias"] = combine(m["bias"] for m in models)
    keys = sorted(set().union(*(m["weights"] for m in models)))
    base["weights"] = {k: combine(m["weights"].get(k, zero) for m in models) for k in keys}
    return base


def operating_point(dev, predictions, floors, cutoffs):
    choices = []
    for cutoff in cutoffs:
        measures = {k: routing(rows, predictions[k], cutoff) for k, rows in dev.items()}
        if all(run["captured"] >= floors[k] for k, run in measures.items()):
            fp = sum(r["false"] for r in measures.values())
            found = sum(r["captured"] for r in measures.values())
            choices.append((fp, -found, cutoff, measures))
    # Identical observed decisions at two cutoffs favor recall on borderline inputs.
    return min(choices, default=None)


def select(models, dev):
    floors, trials = {}, {}
    best_key = selected = chosen = None
    for name, model in models.items():
        vectors = {key: [scores(model, r.text) for r in rows] for key, rows in dev.items()}
        if name == "v3":
            floors = {key: routing(rows, vectors[key], model["cutoff"])["captured"]
                      for key, rows in dev.items()}
        if not floors:
            raise ValueError("Compare to V3 before selecting a candidate")
        correct = {k: classification(rows, vectors[k])["correct"] for k, rows in dev.items()}
        trial = dict(topCorrect=correct, features=len(model["weights"]), selectedCutoff=None,
                     atV3Cutoff={k: routing(rows, vectors[k], models["v3"]["cutoff"])
                                 for k, rows in dev.items()})
        trials[name] = trial
        pick = operating_point(dev, vectors, floors, [model["cutoff"]] if name == "v3" else CUTOFFS)
        if pick is None:
            print(name, "rejected by recall floor", flush=True)
            continue
        fp, neg_found, threshold, route = pick
        trial.update(selectedCutoff=threshold, routing=route)
        print(name, "cutoff", threshold, "false", fp, "captured", -neg_found,
              "correct", sum(correct.values()), flush=True)
        key = (fp, neg_found, -sum(correct.values()))
        if best_key is None or key < best_key:
            best_key, selected, chosen = key, name, dict(model, cutoff=threshold)
    return chosen, dict(floors=floors, candidates=trials, selected=selected)


def train(jobs):
    old, recent, pairs, dev = training_sets()
    # One representative per original six-row expansion when estimating support.
    common = vocabulary(old[::6] + recent + pairs, tokens)
    models = {"v3": json.loads((V3 / "combined.json").read_text(encoding="utf-8"))}
    with ProcessPoolExecutor(max_workers=jobs) as pool:
        futures = {name: pool.submit(robust_fit, old, recent + pairs * exposure, dropout=drop,
                                     repeats=3, seed=seed, common=common if context else None,
                                     ranking=contrasts if name in RANKED else None)
                   for name, (context, drop, exposure, seed) in (FITS | RANKED).items()}
        for name, fit in futures.items():
            models[name] = fit.result()
    for name, parts in BLENDS.items():
        models[name] = average([models[k] for k in parts])
    model, summary = select(models, dev)
    summary.update(training=len(old + recent + pairs), newMessages=len(pairs),
                   development={k: len(x) for k, x in dev.items()}, commonVocabulary=len(common))
    return model, summary


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--jobs", type=int, choices=range(1, 5), default=2)
    args = parser.parse_args()
    model, report = train(args.jobs)
    print("Selected", report["selected"], model["cutoff"])
    publish(MODEL, packed(model) + "\n", args.check)
    publish(RESULTS / "v4_validation.json", results(report), args.check)


if __name__ == "__main__":
    main()
