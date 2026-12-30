"""Train eligibility and item ranking on held-out neural predictions, including actual errors."""
import argparse
from collections import Counter
from dataclasses import dataclass
import json
from math import sqrt
from pathlib import Path
from random import Random

from model import probabilities
from train import packed, publish, results
from v6_model import sigmoid
from v7_data import Example
from v9_guard import safe_amount
from v10_data import annotations
import v11_data
import v11_model
import v11_network
import v12_candidates as candidates
import v12_oof as oof
from v12_oof import V12

CHECK = V12 / "verifier.json"
CONTROL = V12 / "control.json"
HISTORY = V12 / "training.json"


@dataclass
class Sample:
    key: str
    target: int
    gate: dict
    spans: list
    outcome: str


def samples(predictions):
    annotated = annotations()
    recipe = json.loads(v11_model.RECIPE.read_bytes())["joint11"]
    if any(recipe["ready"][k] for k in ("checker", "aux", "prior")) or recipe["event"]["prior"]:
        raise ValueError("OOF baseline needs only V11 neural scores")
    for row, z in predictions:
        if row.ready is None:
            continue
        gold = row if isinstance(row, Example) else annotated.get(row.id)
        if row.ready and (not gold or not gold.paid or not gold.item):
            # An absent annotation does not mean this proposal is wrong.
            continue
        s = candidates.make(row.text, z)
        if not s:
            continue
        correct = [i for i, c in enumerate(s.alternatives) if row.ready and
                   row.text[slice(*c.item)] == gold.item and row.text[slice(*c.paid)] == gold.paid
                   and not gold.bill]
        if row.ready and len(correct) != 1:
            continue
        index = correct[0] if correct else -1
        winner = max(range(min(5, len(s.alternatives))), key=lambda i: s.alternatives[i].joint)
        active = (safe_amount(row.text) and s.event >= recipe["event"]["cutoff"] and
                  s.alternatives[winner].joint >= recipe["ready"]["cutoff"])
        if active:
            outcome = "false" if not row.ready else "exact" if winner == index else "wrongItem"
        else:
            outcome = "missed" if row.ready else "correctHold"
        spans = [candidates.span_features(s, c, rank) for rank, c in enumerate(s.alternatives)] if row.ready else []
        yield Sample(row.id, index, candidates.gate_features(s), spans, outcome)


def encode(rows, rank):
    counts = Counter()
    for r in rows:
        for f in (r.spans if rank else [r.gate]):
            counts.update(f.keys())
    keys = sorted(k for k, count in counts.items() if count >= 3)
    ids = {k: i for i, k in enumerate(keys)}
    data = []
    for r in rows:
        if rank and len(r.spans) < 2:
            continue
        x = [[(ids[k], v) for k, v in sorted(f.items()) if k in ids] for f in (r.spans if rank else [r.gate])]
        weight = .35 if "-" in r.key else 1.
        # Upweight observed errors only for the head that could repair them.
        if r.outcome in (("wrongItem",) if rank else ("false", "missed")):
            weight *= 1.5
        if r.key.startswith("V12"):
            weight *= 2.
        data.append((x, r.target if rank else int(r.target >= 0), weight))
    return keys, data


def fit_head(rows, rank):
    keys, data = encode(rows, rank)
    rng = Random(1223 if rank else 1213)
    weights = [0.]*len(keys)
    average = [0.]*len(keys)
    for epoch in range(12):
        rng.shuffle(data)
        for xs, y, importance in data:
            active = [[(i, v) for i, v in x if rng.random() >= .12] for x in xs]
            logits = [sum(weights[i]*v for i, v in x) for x in active]
            if rank:
                gradient = probabilities(logits)
                gradient[y] -= 1.
            else:
                gradient = [sigmoid(logits[0])-y]
            step = .085*importance/sqrt(epoch+1)
            for error, x in zip(gradient, active, strict=True):
                for i, v in x:
                    weights[i] -= step*error*v
        if epoch >= 7:
            for i, w in enumerate(weights):
                average[i] += w/5
    return {k: round(w, 8) for k, w in zip(keys, average, strict=True)}


def fit(samples):
    return dict(gate=fit_head(samples, False), rank=fit_head(samples, True))


def score(model, gate, spans):
    def dot(weights, f):
        return sum(weights.get(k, 0.)*v for k, v in sorted(f.items()))
    accept = sigmoid(dot(model["gate"], gate))
    rank = probabilities([dot(model["rank"], f) for f in spans])
    return [accept*p for p in rank]


def run(directory, check, control):
    rows = v11_data.training()
    base = list(samples(oof.load(directory, rows)))
    print("Out of fold", Counter(s.outcome for s in base), flush=True)
    if control:
        publish(CONTROL, packed(fit(base))+"\n", check)
        return
    import v12_data
    fresh = v12_data.load("train")
    raw = v11_network.predict(directory.resolve()/"net", fresh)
    extra = list(samples((r, raw[r.id]) for r in fresh))
    print("New sources", Counter(s.outcome for s in extra), flush=True)
    checker = fit(base+extra)
    publish(CHECK, packed(checker)+"\n", check)
    stats = dict(folds=Counter(s.outcome for s in base), new=Counter(s.outcome for s in extra),
                 gateRows=len(base)+len(extra), rankRows=sum(len(s.spans)>1 for s in base+extra),
                 features={k: len(v) for k, v in checker.items()},
                 errors={s.key:s.outcome for s in base+extra if s.outcome not in ("correctHold", "exact")})
    publish(HISTORY, results(stats), check)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--control", action="store_true")
    args = parser.parse_args()
    run(args.directory, args.check, args.control)
